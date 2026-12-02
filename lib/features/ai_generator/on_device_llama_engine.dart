/// On-device flashcard generation backed by `llamadart`.
library;

import 'dart:convert';

import 'package:llamadart/llamadart.dart';

import 'ai_provider.dart';
import 'local_model_manager.dart';

/// [FlashcardAiEngine] that runs a curated GGUF model entirely offline.
///
/// One engine instance is intentionally short-lived: [generateFromChunk] loads
/// the model, generates one chunk, and always disposes it in a `finally` block
/// so the GGUF never stays resident in RAM after the call.
class OnDeviceLlamaEngine implements FlashcardAiEngine {
  OnDeviceLlamaEngine({required this.model, LocalModelManager? manager})
    : _manager = manager ?? LocalModelManager();

  /// The GGUF model this engine runs.
  final LocalModelInfo model;

  final LocalModelManager _manager;

  /// Context window capped for 6 GB devices, per AGENTS.md.
  static const int _contextSize = 2048;

  /// Leaves enough headroom for a ~650-word chunk plus JSON output.
  static const int _maxOutputTokens = 800;

  @override
  String get name => '${model.displayName} (On-Device)';

  @override
  Future<bool> get isReady => _manager.isDownloaded(model);

  @override
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
  }) async {
    if (!await _manager.isDownloaded(model)) {
      throw StateError(
        '${model.displayName} is not downloaded yet. Download it from the '
        'On-Device settings before generating.',
      );
    }

    final String modelPath = await _manager.pathFor(model);
    final String systemPrompt = _buildSystemPrompt(
      style,
      targetCards,
      startPage,
    );
    String userPrompt = _buildUserPrompt(chunkText, style, targetCards);
    if (model.appendNoThink) {
      userPrompt = '$userPrompt\n/no_think';
    }

    LlamaEngine? engine;
    try {
      engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: ModelParams(contextSize: _contextSize, gpuLayers: 0),
      );

      final LlamaCompletion completion = await engine.complete(
        <LlamaChatMessage>[
          LlamaChatMessage.fromText(
            role: LlamaChatRole.system,
            text: systemPrompt,
          ),
          LlamaChatMessage.fromText(role: LlamaChatRole.user, text: userPrompt),
        ],
        params: const GenerationParams(
          maxTokens: _maxOutputTokens,
          temp: 0.4,
          topK: 40,
          topP: 0.9,
        ),
        enableThinking: false,
      );

      return _parseCards(completion.text, startPage);
    } finally {
      // Never keep a GGUF loaded once the chunk is done.
      await engine?.dispose();
    }
  }

  @override
  Future<bool> testConnection() => isReady;

  // ---------------------------------------------------------------- prompts

  String _buildSystemPrompt(CardStyle style, int targetCards, int startPage) {
    final String styleInstruction = switch (style) {
      CardStyle.qa =>
        'Write question-and-answer cards: a clear question on the front and '
            'a short answer on the back.',
      CardStyle.cloze =>
        'Write cloze cards: mask the key term on the front with {{answer}} '
            'markers and reveal it on the back.',
      CardStyle.mixed =>
        'Write about half question-and-answer cards and half cloze cards. '
            'Mask cloze answers with {{answer}}.',
    };

    return '''
You generate flashcards from textbook text.
Reply with JSON only, no markdown and no explanation:
{"cards":[{"front":"string","back":"string","tag":"string|null","source_page":$startPage}]}

Rules:
- Produce exactly $targetCards cards.
- Every card needs a non-empty front and back.
- Keep fronts under 30 words and backs under 60 words.
- tag is a short 1-3 word topic or null.
- source_page is $startPage unless the text clearly says otherwise.
$styleInstruction
''';
  }

  String _buildUserPrompt(String chunkText, CardStyle style, int targetCards) {
    final String clozeHint =
        style == CardStyle.cloze || style == CardStyle.mixed
        ? '\nFor cloze cards, mark answers like: The {{capital of France}} is Paris.'
        : '';
    return '''Text chunk:
---
$chunkText
---
$clozeHint
Generate exactly $targetCards flashcards as JSON now.''';
  }

  // ---------------------------------------------------------------- parsing

  List<GeneratedCardDraft> _parseCards(String rawOutput, int startPage) {
    final String cleaned = _cleanModelOutput(rawOutput);
    final dynamic decoded = jsonDecode(cleaned);

    final List<dynamic> rawCards;
    if (decoded is Map<String, dynamic>) {
      final dynamic cards = decoded['cards'];
      if (cards is! List<dynamic>) {
        throw const FormatException(
          'On-device payload was missing the "cards" array.',
        );
      }
      rawCards = cards;
    } else if (decoded is List<dynamic>) {
      rawCards = decoded;
    } else {
      throw const FormatException('On-device payload was not a JSON object.');
    }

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
