/// AI flashcard generation layer for Folio.
///
/// Every built-in provider talks to an OpenAI-compatible
/// `/chat/completions` endpoint over `dio`. API keys live in
/// `flutter_secure_storage` and never leave the device.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'local_model_manager.dart';
import 'on_device_llama_engine.dart';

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
enum AiProviderPreset { gemini, groq, openrouter, custom, onDevice }

extension AiProviderPresetInfo on AiProviderPreset {
  String get label => switch (this) {
    AiProviderPreset.gemini => 'Gemini 2.5 Flash (Free Tier)',
    AiProviderPreset.groq => 'Groq Free API',
    AiProviderPreset.openrouter => 'OpenRouter Community Models',
    AiProviderPreset.custom => 'Custom / Local Ollama',
    AiProviderPreset.onDevice => 'On-Device Offline',
  };

  String get subtitle => switch (this) {
    AiProviderPreset.gemini => 'Google AI Studio',
    AiProviderPreset.groq => 'Llama 3.1 8B Instant',
    AiProviderPreset.openrouter => 'Free Auto-Router',
    AiProviderPreset.custom => 'localhost:11434',
    AiProviderPreset.onDevice => 'Private llama.cpp GGUF inference',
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
    AiProviderPreset.gemini => 'gemini-2.5-flash',
    AiProviderPreset.groq => 'llama-3.1-8b-instant',
    AiProviderPreset.openrouter => 'openrouter/free',
    AiProviderPreset.custom => '',
    AiProviderPreset.onDevice => 'Qwen3-1.7B-Instruct',
  };

  /// Models tried automatically when the default is not available (HTTP 404).
  List<String> get fallbackModels => switch (this) {
    AiProviderPreset.gemini => const <String>['gemini-2.5-flash-lite'],
    _ => const <String>[],
  };

  /// Whether this preset requires a user-pasted API key.
  bool get requiresApiKey => this != AiProviderPreset.onDevice;

  /// Whether this preset is HTTP-based (as opposed to local llamadart).
  bool get isHttp => this != AiProviderPreset.onDevice;
}

/// Secure storage keys for AI settings.
class _AiSettingsKeys {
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
    this.selectedModels = const <AiProviderPreset, String>{},
  });

  final AiProviderPreset preset;
  final String apiKey;
  final String? customBaseUrl;
  final String? customModel;

  /// Model chosen from the live catalog, keyed by provider preset.
  final Map<AiProviderPreset, String> selectedModels;

  /// The chosen model for [provider], or `null` when the default applies.
  String? selectedModelFor(AiProviderPreset provider) {
    final String? value = selectedModels[provider]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// The model ID that will actually be sent for the active preset.
  String get activeModel {
    if (preset == AiProviderPreset.custom) {
      return selectedModelFor(preset) ?? customModel?.trim() ?? '';
    }
    return selectedModelFor(preset) ?? preset.defaultModel;
  }

  AiSettings copyWith({
    AiProviderPreset? preset,
    String? apiKey,
    String? customBaseUrl,
    String? customModel,
    Map<AiProviderPreset, String>? selectedModels,
  }) {
    return AiSettings(
      preset: preset ?? this.preset,
      apiKey: apiKey ?? this.apiKey,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      customModel: customModel ?? this.customModel,
      selectedModels: selectedModels ?? this.selectedModels,
    );
  }
}

/// Thrown when the user cancels an in-flight generation.
class GenerationCancelled implements Exception {
  const GenerationCancelled();

  @override
  String toString() => 'Generation cancelled.';
}

/// Recovers every complete `{...}` object that looks like a flashcard.
///
/// Local models occasionally hit the token cap mid-array, leaving valid cards
/// followed by a truncated tail. A balanced-brace scanner recovers the cards
/// that did finish so one bad character never discards an entire chunk.
/// String literals are skipped so braces inside a card's text stay harmless.
List<dynamic> salvageCompleteCardObjects(String text) {
  final List<dynamic> cards = <dynamic>[];
  int cursor = 0;
  while (cursor < text.length) {
    final int start = text.indexOf('{', cursor);
    if (start < 0) {
      break;
    }

    int depth = 0;
    bool inString = false;
    bool escaped = false;
    int end = -1;
    for (int index = start; index < text.length; index += 1) {
      final String char = text[index];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == '\\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }
      if (char == '"') {
        inString = true;
      } else if (char == '{') {
        depth += 1;
      } else if (char == '}') {
        depth -= 1;
        if (depth == 0) {
          end = index;
          break;
        }
      }
    }

    if (end == -1) {
      // A truncated outer object never closes; try the next opening brace so
      // complete card objects nested inside it still get recovered.
      cursor = start + 1;
      continue;
    }

    final String candidate = text.substring(start, end + 1);
    bool added = false;
    try {
      final dynamic decoded = jsonDecode(candidate);
      if (decoded is Map<String, dynamic> &&
          (decoded.containsKey('front') || decoded.containsKey('back'))) {
        cards.add(decoded);
        added = true;
      }
    } on FormatException {
      // Not a complete card object; keep scanning inside it.
    }
    cursor = added ? end + 1 : start + 1;
  }
  return cards;
}

/// Decodes a JSON payload into card maps, salvaging complete objects from a
/// truncated response. Only throws when nothing at all can be recovered.
List<dynamic> decodeCardPayload(String jsonText) {
  dynamic decoded;
  try {
    decoded = jsonDecode(jsonText);
  } on FormatException {
    decoded = null;
  }

  if (decoded is Map<String, dynamic>) {
    final dynamic cards = decoded['cards'];
    if (cards is List<dynamic>) {
      return cards;
    }
  } else if (decoded is List<dynamic>) {
    return decoded;
  }

  final List<dynamic> salvaged = salvageCompleteCardObjects(jsonText);
  if (salvaged.isEmpty) {
    throw const FormatException(
      'AI response was not valid JSON and no complete cards were recovered.',
    );
  }
  return salvaged;
}

/// Error thrown when a remote provider rejects a request.
///
/// The [message] is already user-facing, so callers can show it verbatim.
class AiRequestException implements Exception {
  const AiRequestException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Turns a provider HTTP status and error body into a short, actionable line.
String describeHttpError(int? statusCode, {dynamic data}) {
  final String? detail = _bodyErrorMessage(data);
  final String base = switch (statusCode) {
    400 => 'HTTP 400 Bad request',
    401 => 'HTTP 401 Invalid API key',
    403 => 'HTTP 403 Access denied',
    404 => 'HTTP 404 Model not available',
    408 => 'HTTP 408 Request timeout',
    413 => 'HTTP 413 Request too large',
    422 => 'HTTP 422 Unprocessable request',
    429 => 'HTTP 429 Rate limit reached',
    final int value when value >= 500 => 'HTTP $value Server error',
    _ =>
      statusCode == null
          ? 'Network request failed'
          : 'HTTP $statusCode Request failed',
  };
  if (detail == null || detail.isEmpty) {
    return base;
  }
  return '$base — $detail';
}

String? _bodyErrorMessage(dynamic data) {
  dynamic body = data;
  if (body is String) {
    final String text = body.trim();
    if (text.isEmpty) {
      return null;
    }
    try {
      body = jsonDecode(text);
    } on FormatException {
      return text.length > 180 ? '${text.substring(0, 180)}…' : text;
    }
  }
  if (body is Map) {
    final dynamic error = body['error'];
    if (error is String && error.trim().isNotEmpty) {
      return error.trim();
    }
    if (error is Map) {
      final dynamic nested = error['message'] ?? error['detail'];
      if (nested != null && nested.toString().trim().isNotEmpty) {
        return nested.toString().trim();
      }
    }
    final dynamic message = body['message'] ?? body['detail'];
    if (message != null && message.toString().trim().isNotEmpty) {
      return message.toString().trim();
    }
  }
  return null;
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
  ///
  /// [onStep] receives short, user-facing progress lines such as
  /// `Pass 1 of 2 · Generating cards locally…`.
  Future<List<GeneratedCardDraft>> generateFromChunk(
    String chunkText,
    int startPage, {
    required int targetCards,
    required CardStyle style,
    void Function(String message)? onStep,
  });

  /// Requests cancellation of an in-flight generation. Safe to call when idle.
  Future<void> cancel() async {}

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
    this.modelOverride,
    String? apiKey,
    Dio? client,
    FlutterSecureStorage? storage,
  }) : _apiKey = apiKey?.trim(),
       _storage = storage ?? const FlutterSecureStorage(),
       _dio = client ?? Dio() {
    final base = preset.baseUrl ?? customBaseUrl;
    _baseUrl = base == null || base.isEmpty
        ? ''
        : base.replaceAll(RegExp(r'/+$'), '');
    _model = _resolveModel();
  }

  final AiProviderPreset preset;
  final String? customBaseUrl;
  final String? customModel;

  /// A model chosen from the live catalog; takes priority over the default.
  final String? modelOverride;
  String? _apiKey;
  final FlutterSecureStorage _storage;
  final Dio _dio;

  String _baseUrl = '';
  String _model = '';

  @override
  String get name => preset.label;

  @override
  Future<bool> get isReady async {
    if (!preset.isHttp || _baseUrl.isEmpty) {
      return false;
    }
    if (preset == AiProviderPreset.custom) {
      return true;
    }
    final key = await _readKey();
    return key != null && key.isNotEmpty;
  }

  @override
  Future<void> cancel() async {
    // HTTP requests complete quickly; there is no local model to unload.
  }

  /// Configure the engine from a saved [AiSettings].
  Future<void> configure(AiSettings settings) async {
    _apiKey = settings.apiKey.trim();
    _baseUrl = settings.customBaseUrl ?? preset.baseUrl ?? '';
    _baseUrl = _baseUrl.replaceAll(RegExp(r'/+$'), '');
    _model =
        (settings.selectedModelFor(preset) ??
                modelOverride ??
                settings.customModel ??
                preset.defaultModel)
            .trim();
    await _persist(settings);
  }

  String _resolveModel() {
    final String candidate =
        (modelOverride ?? customModel ?? preset.defaultModel).trim();
    return candidate.isEmpty ? preset.defaultModel.trim() : candidate;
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
    final String? direct = _apiKey;
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }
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
    void Function(String message)? onStep,
  }) async {
    if (_baseUrl.isEmpty) {
      throw const AiRequestException(
        'No base URL is configured. Enter a base URL in Settings first.',
      );
    }
    final String key = (await _readKey()) ?? '';
    if (key.isEmpty && preset != AiProviderPreset.custom) {
      throw StateError('No API key configured for $name.');
    }

    onStep?.call('Contacting ${preset.label}…');
    final systemPrompt = _buildSystemPrompt(style, targetCards, startPage);
    final userPrompt = _buildUserPrompt(chunkText, style);

    final Map<String, dynamic> request = <String, dynamic>{
      'messages': <Map<String, dynamic>>[
        <String, dynamic>{'role': 'system', 'content': systemPrompt},
        <String, dynamic>{'role': 'user', 'content': userPrompt},
      ],
      'temperature': 0.4,
    };

    Response response;
    try {
      response = await _chatWithModelFallback(key, <String, dynamic>{
        ...request,
        'response_format': <String, dynamic>{'type': 'json_object'},
      });
    } on AiRequestException catch (error) {
      // Many free OpenRouter and Groq models reject json_object mode with a
      // 400/422. The prompt already demands JSON, so retry without it once.
      if (error.statusCode == 400 || error.statusCode == 422) {
        onStep?.call('Retrying without JSON mode…');
        response = await _chatWithModelFallback(key, request);
      } else {
        rethrow;
      }
    }

    final content = _extractContent(response);
    return _parseCards(content, startPage);
  }

  /// Light connectivity handshake that throws an actionable
  /// [AiRequestException] when the endpoint rejects the request.
  Future<void> verifyConnection() async {
    if (_baseUrl.isEmpty) {
      throw const AiRequestException(
        'Enter a base URL before testing the connection.',
      );
    }
    final String key = (await _readKey()) ?? '';
    if (key.isEmpty && preset != AiProviderPreset.custom) {
      throw const AiRequestException('Paste an API key before testing.');
    }
    await _chatWithModelFallback(key, <String, dynamic>{
      'messages': <Map<String, dynamic>>[
        <String, dynamic>{'role': 'user', 'content': 'Reply with exactly: OK'},
      ],
      'temperature': 0,
      'max_tokens': 16,
    });
  }

  @override
  Future<bool> testConnection() async {
    try {
      await verifyConnection();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------ post

  Future<Response> _chatWithModelFallback(
    String apiKey,
    Map<String, dynamic> request,
  ) async {
    final List<String> models = <String>[];
    if (_model.isNotEmpty && !models.contains(_model)) {
      models.add(_model);
    }
    for (final String fallback in preset.fallbackModels) {
      if (fallback.isNotEmpty && !models.contains(fallback)) {
        models.add(fallback);
      }
    }
    if (models.isEmpty) {
      throw const AiRequestException(
        'No model is configured. Choose a model in Settings first.',
      );
    }

    AiRequestException? last;
    for (final String model in models) {
      try {
        return await _postWithRetry(_chatUrl, <String, dynamic>{
          ...request,
          'model': model,
        }, apiKey);
      } on AiRequestException catch (error) {
        last = error;
        // A 404 means this specific model is gone; try the preset fallback.
        if (error.statusCode != 404) {
          rethrow;
        }
      }
    }
    throw last ??
        const AiRequestException(
          'HTTP 404 Model not available',
          statusCode: 404,
        );
  }

  Future<Response> _postWithRetry(
    String url,
    Map<String, dynamic> body,
    String apiKey, {
    int maxRetries = 3,
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    // OpenRouter asks for optional referral headers; they are harmless
    // elsewhere and help with free-tier attribution.
    if (preset == AiProviderPreset.openrouter) {
      headers['HTTP-Referer'] = 'https://folio.app/';
      headers['X-Title'] = 'Folio';
    }

    DioException? last;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        return await _dio.post(
          url,
          data: jsonEncode(body),
          options: Options(
            headers: headers,
            receiveTimeout: const Duration(minutes: 2),
            sendTimeout: const Duration(minutes: 2),
            connectTimeout: const Duration(seconds: 30),
          ),
        );
      } on DioException catch (e) {
        last = e;
        final int? status = e.response?.statusCode;
        final bool retryable =
            status == 429 ||
            status == 500 ||
            status == 502 ||
            status == 503 ||
            status == 504 ||
            e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout;
        if (!retryable || attempt == maxRetries) {
          throw _toRequestException(e);
        }
        final int delay = math.pow(2, attempt).toInt() * 1000;
        await Future.delayed(Duration(milliseconds: delay));
      }
    }
    throw _toRequestException(last!);
  }

  AiRequestException _toRequestException(DioException error) {
    if (error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return const AiRequestException(
        'The model took longer than 2 minutes to respond. Try a smaller '
        'model or fewer cards.',
      );
    }
    if (error.type == DioExceptionType.connectionTimeout) {
      return const AiRequestException(
        'Could not reach the provider within 30 seconds. Check your internet '
        'connection and base URL.',
      );
    }
    if (error.type == DioExceptionType.connectionError) {
      return const AiRequestException(
        'Network error — check your internet connection and base URL.',
      );
    }
    final int? status = error.response?.statusCode;
    return AiRequestException(
      describeHttpError(status, data: error.response?.data),
      statusCode: status,
    );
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
    if (content is List<dynamic>) {
      final StringBuffer buffer = StringBuffer();
      for (final dynamic part in content) {
        if (part is Map) {
          final dynamic text = part['text'];
          if (text != null) {
            buffer.write(text);
          }
        } else if (part is String) {
          buffer.write(part);
        }
      }
      final String joined = buffer.toString().trim();
      if (joined.isEmpty) {
        throw FormatException('AI message had no usable text.');
      }
      return joined;
    }
    return content.toString();
  }

  List<GeneratedCardDraft> _parseCards(String content, int startPage) {
    final String cleaned = _stripThinkBlocks(content);
    final String jsonText = _extractJson(cleaned);
    final List<dynamic> rawCards = decodeCardPayload(jsonText);

    final List<GeneratedCardDraft> drafts = <GeneratedCardDraft>[];
    for (final dynamic raw in rawCards) {
      if (raw is! Map<String, dynamic>) {
        continue;
      }
      final String front = raw['front']?.toString().trim() ?? '';
      final String back = raw['back']?.toString().trim() ?? '';
      if (front.isEmpty && back.isEmpty) {
        continue;
      }
      final String tag = raw['tag']?.toString().trim() ?? '';
      drafts.add(
        GeneratedCardDraft(
          front: front,
          back: back,
          tag: tag.isEmpty ? null : tag,
          sourcePage: raw['source_page'] is num
              ? (raw['source_page'] as num).toInt()
              : startPage,
        ),
      );
    }
    if (drafts.isEmpty) {
      throw FormatException('AI produced no usable cards.');
    }
    return drafts;
  }

  /// Strips Qwen3-style reasoning blocks and any dangling tags.
  ///
  /// Handles `<think>`, `<thinking>`, attributes on the tag, unclosed blocks
  /// (token-limited reasoning) and the trailing `/no_think` echo.
  static String _stripThinkBlocks(String text) {
    String cleaned = text;
    cleaned = cleaned.replaceAll(
      RegExp(r'<think\b[^>]*>[\s\S]*?</think\s*>', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'<thinking\b[^>]*>[\s\S]*?</thinking\s*>', caseSensitive: false),
      '',
    );
    // Unclosed reasoning blocks swallow the tail; drop them entirely.
    cleaned = cleaned.replaceAll(
      RegExp(r'<think\b[^>]*>[\s\S]*$', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'<thinking\b[^>]*>[\s\S]*$', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(
      RegExp(r'</?think(?:ing)?\s*>', caseSensitive: false),
      '',
    );
    return cleaned.trim();
  }

  /// Pulls the first JSON code fence, falling back to the whole string with
  /// any unclosed markdown fences stripped.
  static String _extractJson(String text) {
    final RegExp fence = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    );
    final Match? match = fence.firstMatch(text);
    if (match != null && match.groupCount >= 1) {
      final String inner = match.group(1)!.trim();
      if (inner.isNotEmpty) {
        return inner;
      }
    }
    return text
        .replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), '')
        .replaceAll('```', '')
        .trim();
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
    final String clozeHint =
        style == CardStyle.cloze || style == CardStyle.mixed
        ? '\nFor cloze cards, wrap the exact key term from the source text in '
              '{{double braces}}.'
        : '';
    return '''SOURCE TEXT:
---
$chunkText
---
$clozeHint
Generate the flashcards now.''';
  }
}

/// Builds the right engine for a [AiProviderPreset].
class AiEngineFactory {
  static FlashcardAiEngine forPreset({
    required AiProviderPreset preset,
    String? customBaseUrl,
    String? customModel,
    String? selectedModelId,
    String? apiKey,
    LocalModelInfo? localModel,
  }) {
    if (preset == AiProviderPreset.onDevice) {
      return OnDeviceLlamaEngine(
        model: localModel ?? LocalModelInfo.curated.first,
      );
    }
    return OpenAiCompatibleEngine(
      preset: preset,
      customBaseUrl: customBaseUrl,
      customModel: customModel,
      modelOverride: selectedModelId,
      apiKey: apiKey,
    );
  }
}
