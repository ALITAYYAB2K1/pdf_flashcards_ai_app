/// On-device flashcard generation backed by `llamadart`.
library;

import 'dart:math' as math;

import 'package:llamadart/llamadart.dart';

import 'ai_provider.dart';
import 'local_model_manager.dart';

/// [FlashcardAiEngine] that runs a curated GGUF model entirely offline.
///
/// One engine instance is intentionally short-lived: [generateFromChunk] loads
/// the model, generates one chunk in several small passes, and always disposes
/// it in a `finally` block so the GGUF never stays resident in RAM after the
/// call. [cancel] disposes the active engine immediately.
class OnDeviceLlamaEngine implements FlashcardAiEngine {
  OnDeviceLlamaEngine({required this.model, LocalModelManager? manager})
    : _manager = manager ?? LocalModelManager();

  /// The GGUF model this engine runs.
  final LocalModelInfo model;

  final LocalModelManager _manager;

  /// Context window capped for 6 GB devices, per AGENTS.md.
  static const int _contextSize = 2048;

  /// Output budget for one pass of at most [_maxCardsPerPass] cards.
  static const int _maxOutputTokens = 1200;

  /// Small passes keep each JSON array short enough to finish before the
  /// 2048-token context or output cap truncates it.
  static const int _maxCardsPerPass = 6;

  LlamaEngine? _activeEngine;
  bool _cancelled = false;

  @override
  String get name => '${model.displayName} (On-Device)';

  @override
  Future<bool> get isReady => _manager.isDownloaded(model);

  @override
  Future<void> cancel() async {
    _cancelled = true;
    final LlamaEngine? engine = _activeEngine;
    _activeEngine = null;
    try {
      await engine?.dispose();
    } catch (_) {
      // Cancellation must never surface as an error in the UI.
    }
  }

  @override
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
    void Function(String message)? onStep,
  }) async {
    _cancelled = false;
    if (!await _manager.isDownloaded(model)) {
      throw StateError(
        '${model.displayName} is not downloaded yet. Download it from the '
        'On-Device settings before generating.',
      );
    }

    final String modelPath = await _manager.pathFor(model);
    final int passes = math.max(1, (targetCards / _maxCardsPerPass).ceil());
    final List<GeneratedCardDraft> drafts = <GeneratedCardDraft>[];

    LlamaEngine? engine;
    try {
      onStep?.call('Loading ${model.displayName}…');
      engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: const ModelParams(contextSize: _contextSize, gpuLayers: 0),
      );
      _activeEngine = engine;
      if (_cancelled) {
        throw const GenerationCancelled();
      }

      for (int pass = 1; pass <= passes; pass += 1) {
        if (_cancelled) {
          throw const GenerationCancelled();
        }
        if (drafts.length >= targetCards) {
          break;
        }

        final int remaining = targetCards - drafts.length;
        final int passTarget = math.min(
          _maxCardsPerPass,
          math.max(1, remaining),
        );
        onStep?.call('Pass $pass of $passes · Generating cards locally…');

        final String systemPrompt = _buildSystemPrompt(
          style,
          passTarget,
          startPage,
          pass,
          passes,
        );
        String userPrompt = _buildUserPrompt(chunkText, style, passTarget);
        if (model.appendNoThink) {
          userPrompt = '$userPrompt\n/no_think';
        }

        final LlamaCompletion completion = await engine.complete(
          <LlamaChatMessage>[
            LlamaChatMessage.fromText(
              role: LlamaChatRole.system,
              text: systemPrompt,
            ),
            LlamaChatMessage.fromText(
              role: LlamaChatRole.user,
              text: userPrompt,
            ),
          ],
          params: const GenerationParams(
            maxTokens: _maxOutputTokens,
            temp: 0.4,
            topK: 40,
            topP: 0.9,
          ),
          enableThinking: false,
        );

        if (_cancelled) {
          throw const GenerationCancelled();
        }

        try {
          drafts.addAll(_parseCards(completion.text, startPage));
        } on FormatException {
          // One malformed pass should not discard cards from the others.
          if (pass == passes && drafts.isEmpty) {
            rethrow;
          }
        }
      }
    } finally {
      final LlamaEngine? active = _activeEngine;
      _activeEngine = null;
      if (identical(active, engine)) {
        await engine?.dispose();
      }
    }

    if (drafts.isEmpty) {
      throw const FormatException('On-device model produced no usable cards.');
    }
    final List<GeneratedCardDraft> unique = _dedupe(drafts);
    return unique.take(targetCards).toList(growable: false);
  }

  @override
  Future<bool> testConnection() => isReady;

  // ---------------------------------------------------------------- prompts

  String _buildSystemPrompt(
    CardStyle style,
    int targetCards,
    int startPage,
    int pass,
    int passes,
  ) {
    final String styleInstruction = switch (style) {
      CardStyle.qa =>
        'Write question-and-answer cards: a clear question on the front and '
            'a short answer on the back.',
      CardStyle.cloze =>
        'Write cloze cards: wrap the key term from the SOURCE TEXT in '
            '{{double braces}} on the front and reveal it on the back.',
      CardStyle.mixed =>
        'Write about half question-and-answer cards and half cloze cards. '
            'Wrap cloze answers in {{double braces}}.',
    };

    return '''
You generate flashcards using ONLY the SOURCE TEXT the user provides.
Do not add outside knowledge, examples, or trivia. Quote key terms exactly as
they appear in the SOURCE TEXT.

Reply with JSON only, no markdown and no explanation:
{"cards":[{"front":"string","back":"string","tag":"string|null","source_page":$startPage}]}

Rules:
- Produce up to $targetCards cards for pass $pass of $passes.
- Use distinct facts from the SOURCE TEXT; do not repeat earlier cards.
- Every card needs a non-empty front and back.
- Keep fronts under 30 words and backs under 60 words.
- tag is a short 1-3 word topic from the SOURCE TEXT, or null.
- source_page is $startPage unless the text clearly says otherwise.
$styleInstruction
''';
  }

  String _buildUserPrompt(String chunkText, CardStyle style, int targetCards) {
    final String clozeHint =
        style == CardStyle.cloze || style == CardStyle.mixed
        ? '\nFor cloze cards, wrap the exact key term from the SOURCE TEXT in '
              '{{double braces}}.'
        : '';
    return '''SOURCE TEXT:
---
$chunkText
---
$clozeHint
Generate up to $targetCards flashcards from this SOURCE TEXT as JSON now.''';
  }

  // ---------------------------------------------------------------- parsing

  List<GeneratedCardDraft> _parseCards(String rawOutput, int startPage) {
    final String cleaned = _cleanModelOutput(rawOutput);
    final List<dynamic> rawCards = decodeCardPayload(cleaned);

    final List<GeneratedCardDraft> drafts = <GeneratedCardDraft>[];
    for (final dynamic rawCard in rawCards) {
      if (rawCard is! Map<String, dynamic>) {
        continue;
      }
      final String front = rawCard['front']?.toString().trim() ?? '';
      final String back = rawCard['back']?.toString().trim() ?? '';
      if (front.isEmpty && back.isEmpty) {
        continue;
      }
      final String tag = rawCard['tag']?.toString().trim() ?? '';
      final dynamic rawPage = rawCard['source_page'];
      drafts.add(
        GeneratedCardDraft(
          front: front,
          back: back,
          tag: tag.isEmpty ? null : tag,
          sourcePage: rawPage is num ? rawPage.toInt() : startPage,
        ),
      );
    }

    if (drafts.isEmpty) {
      throw const FormatException('On-device model produced no usable cards.');
    }
    return drafts;
  }

  /// Removes repeated cards that overlap between passes.
  static List<GeneratedCardDraft> _dedupe(List<GeneratedCardDraft> drafts) {
    final Map<String, GeneratedCardDraft> unique =
        <String, GeneratedCardDraft>{};
    for (final GeneratedCardDraft draft in drafts) {
      final String key = '${draft.front}|${draft.back}'
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim();
      if (key.isEmpty) {
        continue;
      }
      unique.putIfAbsent(key, () => draft);
    }
    return unique.values.toList(growable: false);
  }

  /// Removes reasoning blocks and markdown fences, then isolates the JSON body.
  static String _cleanModelOutput(String text) {
    String cleaned = text;

    cleaned = cleaned.replaceAll(
      RegExp(r'<think\b[^>]*>[\s\S]*?</think\s*>', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'<thinking\b[^>]*>[\s\S]*?</thinking\s*>', caseSensitive: false),
      '',
    );
    // Unclosed reasoning blocks: drop everything from the opening tag on.
    cleaned = cleaned.replaceAll(
      RegExp(r'<think\b[^>]*>[\s\S]*$', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'<thinking\b[^>]*>[\s\S]*$', caseSensitive: false),
      '',
    );
    // Stray opening/closing tags.
    cleaned = cleaned.replaceAll(
      RegExp(r'</?think(?:ing)?\s*>', caseSensitive: false),
      '',
    );
    // Markdown fences, with or without a `json` language tag.
    cleaned = cleaned.replaceAll(
      RegExp(r'```(?:json)?', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll('```', '');
    cleaned = cleaned.replaceAll('/no_think', '').trim();

    final int start = cleaned.indexOf('{');
    final int end = cleaned.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return cleaned.substring(start, end + 1);
    }
    return cleaned;
  }
}
