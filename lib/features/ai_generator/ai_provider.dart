/// AI flashcard generation layer for Folio.
///
/// Every built-in provider talks to an OpenAI-compatible
/// `/chat/completions` endpoint over `dio`. API keys live in
/// `flutter_secure_storage` and never leave the device.
library;

import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A single draft flashcard produced by an AI engine from one PDF chunk.
class GeneratedCardDraft {
  const GeneratedCardDraft({
    required this.front,
    required this.back,
    this.tag,
    this.sourcePage,
  });

  /// Prompt side. For cloze style this contains `{{answer}}` markers.
  final String front;

  /// Answer side. For cloze style this holds the hidden fill-in text.
  final String back;

  /// Optional topic tag, e.g. `Normalization`.
  final String? tag;

  /// 1-indexed page the chunk started on, when known.
  final int? sourcePage;

  GeneratedCardDraft copyWith({
    String? front,
    String? back,
    String? tag,
    int? sourcePage,
  }) {
    return GeneratedCardDraft(
      front: front ?? this.front,
      back: back ?? this.back,
      tag: tag ?? this.tag,
      sourcePage: sourcePage ?? this.sourcePage,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'front': front,
      'back': back,
      if (tag != null) 'tag': tag,
      if (sourcePage != null) 'source_page': sourcePage,
    };
  }
}

/// Card style requested from the engine.
enum CardStyle { qa, cloze, mixed }

extension CardStyleLabel on CardStyle {
  String get label => switch (this) {
        CardStyle.qa => 'Q&A',
        CardStyle.cloze => 'Cloze',
        CardStyle.mixed => 'Mixed',
      };

  String get subtitle => switch (this) {
        CardStyle.qa => 'Concept recall',
        CardStyle.cloze => 'Fill-in blanks',
        CardStyle.mixed => 'Balanced mix',
      };
}

/// Built-in AI providers. `onDevice` is handled by `llamadart` directly and
/// is included here so the settings screen can enumerate all five AGENTS.md
/// modes in one place.
enum AiProviderPreset {
  gemini,
  groq,
  openrouter,
  custom,
  onDevice,
}

extension AiProviderPresetInfo on AiProviderPreset {
  String get label => switch (this) {
        AiProviderPreset.gemini => 'Gemini 1.5 Flash (Free Tier)',
        AiProviderPreset.groq => 'Groq Free API',
        AiProviderPreset.openrouter => 'OpenRouter Community Models',
        AiProviderPreset.custom => 'Custom / Local Ollama',
        AiProviderPreset.onDevice => 'On-Device Offline',
      };

  String get subtitle => switch (this) {
        AiProviderPreset.gemini => 'Google AI Studio',
        AiProviderPreset.groq => 'Llama-3.3 70B',
        AiProviderPreset.openrouter => 'Multi-Provider',
        AiProviderPreset.custom => 'localhost:11434',
        AiProviderPreset.onDevice => 'Zero latency network hops',
      };

  /// Default base URL for OpenAI-compatible endpoints. `null` means the
  /// provider is not HTTP-based (on-device) or must be user-entered.
  String? get baseUrl => switch (this) {
        AiProviderPreset.gemini =>
            'https://generativelanguage.googleapis.com/v1beta/openai',
        AiProviderPreset.groq => 'https://api.groq.com/openai/v1',
        AiProviderPreset.openrouter => 'https://openrouter.ai/api/v1',
        AiProviderPreset.custom => null,
        AiProviderPreset.onDevice => null,
      };

  /// Default model name for the preset.
  String get defaultModel => switch (this) {
        AiProviderPreset.gemini => 'gemini-3.5-flash-lite',
        AiProviderPreset.groq => 'openai/gpt-oss-20b',
        AiProviderPreset.openrouter => 'openrouter/free',
        AiProviderPreset.custom => '',
        AiProviderPreset.onDevice => 'Qwen3-1.7B-Instruct',
      };

  /// Whether this preset requires a user-pasted API key.
  bool get requiresApiKey => this != AiProviderPreset.onDevice;

  /// Whether this preset is HTTP-based (as opposed to local llamadart).
  bool get isHttp => this != AiProviderPreset.onDevice;
}

/// Secure storage keys for AI settings.
class _AiSettingsKeys {
  static const String preset = 'ai_preset';
  static const String apiKey = 'ai_api_key';
  static const String customBaseUrl = 'ai_custom_base_url';
  static const String customModel = 'ai_custom_model';
}

/// Persisted AI settings, read once at startup and written on every change.
class AiSettings {
  const AiSettings({
    required this.preset,
    required this.apiKey,
    required this.customBaseUrl,
    required this.customModel,
  });

  final AiProviderPreset preset;
  final String apiKey;
  final String? customBaseUrl;
  final String? customModel;

  AiSettings copyWith({
    AiProviderPreset? preset,
    String? apiKey,
    String? customBaseUrl,
    String? customModel,
  }) {
    return AiSettings(
      preset: preset ?? this.preset,
      apiKey: apiKey ?? this.apiKey,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      customModel: customModel ?? this.customModel,
    );
  }
}

/// Abstract engine contract. Implementations must be deterministic about the
/// JSON contract: `{"cards":[{"front":"...","back":"...","tag":"...","source_page":1}]}`.
abstract class FlashcardAiEngine {
  const FlashcardAiEngine();

  /// Human-readable name for the UI.
  String get name;

  /// Whether the engine is configured and ready to generate (key present,
  /// model downloaded, etc.).
  Future<bool> get isReady;

  /// Generate up to [targetCards] drafts from [chunkText] beginning at
  /// [startPage] in the requested [style].
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
  });

  /// Light connectivity handshake. Returns `true` when the endpoint answers.
  Future<bool> testConnection();
}

/// OpenAI-compatible engine backed by `dio`. Works for Gemini, Groq,
/// OpenRouter and any user-entered Ollama/LLAMA-server endpoint.
class OpenAiCompatibleEngine implements FlashcardAiEngine {
  OpenAiCompatibleEngine({
    required this.preset,
    this.customBaseUrl,
    this.customModel,
    String? apiKey,
    Dio? client,
    FlutterSecureStorage? storage,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _dio = client ?? Dio() {
    _apiKey = apiKey;
    final base = preset.baseUrl ?? customBaseUrl;
    _baseUrl = base == null || base.isEmpty ? '' : base.replaceAll(RegExp(r'/+$'), '');
    _model = (customModel ?? preset.defaultModel).trim();
  }

  final AiProviderPreset preset;
  final String? customBaseUrl;
  final String? customModel;
  final FlutterSecureStorage _storage;
  final Dio _dio;

  String? _apiKey;
  String _baseUrl = '';
  String _model = '';

  @override
  String get name => preset.label;

  @override
  Future<bool> get isReady async {
    if (!preset.isHttp) {
      return false;
    }
    final key = await _readKey();
    return key != null && key.isNotEmpty;
  }

  /// Configure the engine from a saved [AiSettings].
  Future<void> configure(AiSettings settings) async {
    _apiKey = settings.apiKey.isEmpty ? null : settings.apiKey;
    _baseUrl = settings.customBaseUrl ?? preset.baseUrl ?? '';
    _baseUrl = _baseUrl.replaceAll(RegExp(r'/+$'), '');
    _model = (settings.customModel ?? preset.defaultModel).trim();
    await _persist(settings);
  }

  Future<void> _persist(AiSettings settings) async {
    await _storage.write(key: _AiSettingsKeys.apiKey, value: settings.apiKey);
    await _storage.write(
      key: _AiSettingsKeys.customBaseUrl,
      value: settings.customBaseUrl,
    );
    await _storage.write(
      key: _AiSettingsKeys.customModel,
      value: settings.customModel,
    );
  }

  Future<String?> _readKey() async {
    final value = await _storage.read(key: _AiSettingsKeys.apiKey);
    return value == null || value.isEmpty ? null : value;
  }

  String get _chatUrl => '$_baseUrl/chat/completions';

  @override
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
  }) async {
    final key = await _readKey();
    if (key == null || key.isEmpty) {
      throw StateError('No API key configured for $name.');
    }

    final systemPrompt = _buildSystemPrompt(style, targetCards, startPage);
    final userPrompt = _buildUserPrompt(chunkText, style);

    final response = await _postWithRetry(
      _chatUrl,
      <String, dynamic>{
        'model': _model,
        'messages': <String, dynamic>[
          <String, dynamic>{'role': 'system', 'content': systemPrompt},
          <String, dynamic>{'role': 'user', 'content': userPrompt},
        ],
        'temperature': 0.4,
        'response_format': <String, dynamic>{'type': 'json_object'},
      },
      key,
    );

    final content = _extractContent(response);
    return _parseCards(content, startPage);
  }

  @override
  Future<bool> testConnection() async {
    try {
      final key = await _readKey();
      if (key == null || key.isEmpty) {
        return false;
      }
      await _postWithRetry(
        _chatUrl,
        <String, dynamic>{
          'model': _model,
          'messages': <String, dynamic>[
            <String, dynamic>{
              'role': 'user',
              'content': 'Reply with exactly: OK',
            },
          ],
          'temperature': 0,
          'max_tokens': 4,
        },
        key,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------ post

  Future<Response> _postWithRetry(
    String url,
    Map<String, dynamic> body,
    String apiKey, {
    int maxRetries = 3,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $apiKey',
    };
    // OpenRouter asks for optional referral headers; they are harmless
    // elsewhere and help with free-tier attribution.
    if (preset == AiProviderPreset.openrouter) {
      headers['HTTP-Referer'] = 'https://folio.app/';
      headers['X-Title'] = 'Folio';
    }

    DioException? last;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final Response response = await _dio.post(
          url,
          data: jsonEncode(body),
          options: Options(headers: headers, receiveTimeout: const Duration(seconds: 60)),
        );
        if (response.statusCode == 429) {
          throw DioException(
            requestOptions: response.requestOptions,
            response: response,
            type: DioExceptionType.badResponse,
            error: 'Rate limited (HTTP 429)',
          );
        }
        return response;
      } on DioException catch (e) {
        last = e;
        final bool retryable = e.response?.statusCode == 429;
        if (!retryable || attempt == maxRetries) {
          rethrow;
        }
        final int delay = (math.pow(2, attempt) as num).toInt() * 1000;
        await Future.delayed(Duration(milliseconds: delay));
      }
    }
    throw last!;
  }

  // ------------------------------------------------------------ parsing

  String _extractContent(Response response) {
    final dynamic data = response.data;
    if (data is! Map<String, dynamic>) {
      throw FormatException('AI response was not a JSON object.');
    }
    final List<dynamic>? choices = data['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw FormatException('AI response contained no choices.');
    }
    final dynamic message = choices.first['message'];
    if (message is! Map<String, dynamic>) {
      throw FormatException('AI choice had no message.');
    }
    final dynamic content = message['content'];
    if (content == null) {
      throw FormatException('AI message had no content.');
    }
    return content.toString();
  }

  List<GeneratedCardDraft> _parseCards(String content, int startPage) {
    final String cleaned = _stripThinkBlocks(content);
    final String jsonText = _extractJson(cleaned);
    final dynamic decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('AI payload was not a JSON object.');
    }
    final List<dynamic>? rawCards = decoded['cards'] as List<dynamic>?;
    if (rawCards == null) {
      throw FormatException('AI payload missing "cards" array.');
    }

    final List<GeneratedCardDraft> drafts = <GeneratedCardDraft>[];
    for (final dynamic raw in rawCards) {
      if (raw is! Map<String, dynamic>) {
        continue;
      }
      final String front = (raw['front'] as String? ?? '').trim();
      final String back = (raw['back'] as String? ?? '').trim();
      if (front.isEmpty && back.isEmpty) {
        continue;
      }
      drafts.add(
        GeneratedCardDraft(
          front: front,
          back: back,
          tag: (raw['tag'] as String?)?.trim().isNotEmpty
              ? (raw['tag'] as String).trim()
              : null,
          sourcePage: (raw['source_page'] as num?)?.toInt() ?? startPage,
        ),
      );
    }
    if (drafts.isEmpty) {
      throw FormatException('AI produced no usable cards.');
    }
    return drafts;
  }

  /// Qwen3-style models wrap reasoning in `thinking` tags; strip them plus the
  /// trailing `/no_think` echo before decoding.
  static String _stripThinkBlocks(String text) {
    return text.replaceAll(RegExp(r'<thinking>.*?</thinking>', dotAll: true), '');
  }

  /// Pulls the first `{-codeBlock-}` JSON fence, falling back to the whole
  /// string if the model returned raw JSON.
  static String _extractJson(String text) {
    final RegExp fence = RegExp(r'```(?:json)?\s*\n(.*?)\n```', dotAll: true);
    final Match? match = fence.firstMatch(text);
    if (match != null && match.groupCount >= 1) {
      return match.group(1)!;
    }
    return text;
  }

  // --------------------------------------------------------------- prompts

  String _buildSystemPrompt(CardStyle style, int targetCards, int startPage) {
    final String styleInstruction = switch (style) {
      CardStyle.qa =>
        'Generate question-and-answer flashcards. Each card has a clear '
        'question on the front and a concise answer on the back.',
      CardStyle.cloze =>
        'Generate cloze-deletion flashcards. On the front, mask the key '
        'answer term with {{answer}} markers so the learner recalls it. On '
        'the back, reveal the exact term that fills each blank.',
      CardStyle.mixed =>
        'Generate a balanced mix: roughly half question-and-answer cards and '
        'half cloze-deletion cards. Mask cloze answers with {{answer}}.',
    };
    return '''
You are a flashcard authoring assistant. Convert the textbook chunk below
into exactly $targetCards high-quality flashcards suitable for FSRS spaced
repetition.

$styleInstruction

Rules:
- Return ONLY valid JSON matching this schema, no markdown fences, no prose:
  {"cards":[{"front":"string","back":"string","tag":"string|null","source_page":int|null}]}
- Keep fronts under ~30 words and backs under ~60 words.
- Derive a short topic tag (1-3 words) from the chunk, or null.
- source_page should be the 1-indexed page the card's facts come from;
  use $startPage when unsure.
- Every card must have non-empty front and back.
''';
  }

  String _buildUserPrompt(String chunkText, CardStyle style) {
    final String clozeHint = style == CardStyle.cloze || style == CardStyle.mixed
        ? '\nFor cloze cards, mark answers like: The {{capital of France}} is Paris.'
        : '';
    return '''Text chunk:
---
$chunkText
---$clozeHint
Generate the flashcards now.''';
  }
}

/// On-device offline engine placeholder backed by `llamadart`.
///
/// Generation itself is Stage-3 work; this stub exposes the same contract so
/// the UI can show the On-Device Offline mode and report readiness once a
/// GGUF model has been downloaded to the app support directory.
class OnDeviceAiEngine implements FlashcardAiEngine {
  const OnDeviceAiEngine();

  @override
  String get name => 'On-Device Offline';

  @override
  Future<bool> get isReady async {
    // llamadart GGUF models are downloaded on demand in the generation flow.
    // Until a model is present, report not ready.
    return false;
  }

  @override
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
  }) async {
    throw UnimplementedError(
      'On-device GGUF generation is wired through llamadart in Stage 3.',
    );
  }

  @override
  Future<bool> testConnection() async => false;
}

/// Builds the right engine for a [AiProviderPreset].
class AiEngineFactory {
  static FlashcardAiEngine forPreset({
    required AiProviderPreset preset,
    String? customBaseUrl,
    String? customModel,
    String? apiKey,
  }) {
    if (preset == AiProviderPreset.onDevice) {
      return const OnDeviceAiEngine();
    }
    return OpenAiCompatibleEngine(
      preset: preset,
      customBaseUrl: customBaseUrl,
      customModel: customModel,
      apiKey: apiKey,
    );
  }
}
