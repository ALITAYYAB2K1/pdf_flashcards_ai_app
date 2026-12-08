/// Live model discovery for OpenAI-compatible providers.
///
/// Every built-in HTTP preset exposes a `/models` endpoint. The catalog is
/// fetched on demand so the picker always reflects what the free tier offers
/// today instead of a hard-coded list that goes stale.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import 'ai_provider.dart';

/// One model returned by a provider's model-list endpoint.
class RemoteModelInfo {
  const RemoteModelInfo({
    required this.id,
    required this.name,
    required this.isFree,
    required this.providerLabel,
    this.contextLength,
  });

  /// Raw model ID sent to `/chat/completions`.
  final String id;

  /// Human-friendly label for the picker.
  final String name;

  /// Context window in tokens, when the provider reports it.
  final int? contextLength;

  /// Whether this model is usable on the provider's free tier.
  final bool isFree;

  /// Short provider name shown in the picker.
  final String providerLabel;

  /// Compact context label such as `128K ctx`, or `null` when unknown.
  String? get contextLabel {
    final int? length = contextLength;
    if (length == null || length <= 0) {
      return null;
    }
    if (length >= 1000000) {
      final double millions = length / 1000000;
      return '${millions.toStringAsFixed(1)}M ctx';
    }
    if (length >= 1000) {
      final double thousands = length / 1000;
      return '${thousands >= 10 ? thousands.toStringAsFixed(0) : thousands.toStringAsFixed(1)}K ctx';
    }
    return '$length ctx';
  }
}

/// Thrown when a provider's model list cannot be read.
class RemoteModelCatalogException implements Exception {
  const RemoteModelCatalogException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Fetches and normalizes the live model catalog for one preset.
class RemoteModelCatalogService {
  RemoteModelCatalogService({
    required this.preset,
    this.customBaseUrl,
    this.apiKey,
    Dio? client,
  }) : _dio = client ?? Dio();

  final AiProviderPreset preset;
  final String? customBaseUrl;
  final String? apiKey;
  final Dio _dio;

  /// Queries the provider and returns its chat-capable models.
  Future<List<RemoteModelInfo>> fetchModels() async {
    if (preset == AiProviderPreset.onDevice) {
      throw const RemoteModelCatalogException(
        'On-device models are managed in the Offline GGUF section.',
      );
    }
    final String base = _baseUrl();
    if (base.isEmpty) {
      throw const RemoteModelCatalogException(
        'Enter a base URL before fetching models.',
      );
    }
    if (preset == AiProviderPreset.custom) {
      return _fetchCustom(base);
    }
    final dynamic data = await _getJson('$base/models');
    return _parseOpenAiList(data);
  }

  // --------------------------------------------------------------- requests

  String _baseUrl() {
    final String raw = (preset.baseUrl ?? customBaseUrl ?? '').trim();
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  Map<String, String> _headers() {
    final Map<String, String> headers = <String, String>{
      'Accept': 'application/json',
    };
    final String key = (apiKey ?? '').trim();
    if (key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }
    if (preset == AiProviderPreset.openrouter) {
      headers['HTTP-Referer'] = 'https://folio.app/';
      headers['X-Title'] = 'Folio';
    }
    return headers;
  }

  Future<dynamic> _getJson(String url) async {
    try {
      final Response<dynamic> response = await _dio.get<dynamic>(
        url,
        options: Options(
          headers: _headers(),
          receiveTimeout: const Duration(minutes: 2),
          connectTimeout: const Duration(seconds: 30),
        ),
      );
      return _decode(response.data);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        throw const RemoteModelCatalogException(
          'Model catalog request timed out after 2 minutes.',
        );
      }
      if (error.type == DioExceptionType.connectionTimeout) {
        throw const RemoteModelCatalogException(
          'Could not reach the provider within 30 seconds. Check your '
          'internet connection and base URL.',
        );
      }
      if (error.type == DioExceptionType.connectionError) {
        throw const RemoteModelCatalogException(
          'Network error — check your internet connection and base URL.',
        );
      }
      throw RemoteModelCatalogException(
        describeHttpError(
          error.response?.statusCode,
          data: error.response?.data,
        ),
      );
    }
  }

  dynamic _decode(dynamic data) {
    if (data is String) {
      try {
        return jsonDecode(data);
      } on FormatException {
        throw const RemoteModelCatalogException(
          'The provider returned an unreadable model list.',
        );
      }
    }
    return data;
  }

  // ---------------------------------------------------------------- parsing

  List<RemoteModelInfo> _parseOpenAiList(dynamic data) {
    final List<dynamic>? rows = _rows(data);
    if (rows == null) {
      throw const RemoteModelCatalogException(
        'The provider returned no model list.',
      );
    }

    final Map<String, RemoteModelInfo> unique = <String, RemoteModelInfo>{};
    for (final dynamic raw in rows) {
      if (raw is! Map) {
        continue;
      }
      final String rawId = (raw['id'] ?? raw['name'] ?? '').toString().trim();
      if (rawId.isEmpty) {
        continue;
      }
      final String id = _cleanId(rawId);
      if (id.isEmpty || !_isChatModel(id)) {
        continue;
      }
      final String rawName = (raw['name'] ?? raw['display_name'] ?? id)
          .toString()
          .trim();
      unique[id] = RemoteModelInfo(
        id: id,
        name: rawName.isEmpty ? id : rawName,
        contextLength: _contextLength(raw),
        isFree: _isFree(raw),
        providerLabel: _providerLabel,
      );
    }

    final List<RemoteModelInfo> models = unique.values.toList(growable: true);
    if (preset == AiProviderPreset.openrouter) {
      _pinOpenRouterFree(models);
    }
    return models;
  }

  List<RemoteModelInfo> _parseOllamaTags(dynamic data) {
    final List<dynamic>? rows = _rows(data);
    if (rows == null) {
      throw const RemoteModelCatalogException(
        'The local server returned no model list.',
      );
    }

    final Map<String, RemoteModelInfo> unique = <String, RemoteModelInfo>{};
    for (final dynamic raw in rows) {
      if (raw is! Map) {
        continue;
      }
      final String id = (raw['name'] ?? raw['model'] ?? '').toString().trim();
      if (id.isEmpty) {
        continue;
      }
      final Map<dynamic, dynamic> details = raw['details'] is Map
          ? raw['details'] as Map<dynamic, dynamic>
          : const <dynamic, dynamic>{};
      final String family = (details['family'] ?? '').toString().trim();
      unique[id] = RemoteModelInfo(
        id: id,
        name: id,
        contextLength: _contextLength(raw),
        isFree: true,
        providerLabel: family.isEmpty ? 'Ollama' : 'Ollama · $family',
      );
    }
    return unique.values.toList(growable: false);
  }

  List<dynamic>? _rows(dynamic data) {
    if (data is List<dynamic>) {
      return data;
    }
    if (data is Map) {
      final dynamic rows = data['data'] ?? data['models'];
      if (rows is List<dynamic>) {
        return rows;
      }
    }
    return null;
  }

  String _cleanId(String id) {
    if (preset == AiProviderPreset.gemini && id.startsWith('models/')) {
      return id.substring('models/'.length).trim();
    }
    return id;
  }

  bool _isChatModel(String id) {
    final String lower = id.toLowerCase();
    switch (preset) {
      case AiProviderPreset.gemini:
        return !lower.contains('embedding') &&
            !lower.contains('imagen') &&
            !lower.contains('veo') &&
            !lower.contains('aqa');
      case AiProviderPreset.groq:
        return !lower.contains('whisper') &&
            !lower.contains('tts') &&
            !lower.contains('playai') &&
            !lower.contains('guard') &&
            !lower.contains('embedding');
      case AiProviderPreset.custom:
        return !lower.contains('embedding');
      case AiProviderPreset.openrouter:
      case AiProviderPreset.onDevice:
        return true;
    }
  }

  bool _isFree(Map<dynamic, dynamic> raw) {
    switch (preset) {
      case AiProviderPreset.gemini:
      case AiProviderPreset.groq:
      case AiProviderPreset.custom:
        return true;
      case AiProviderPreset.openrouter:
        final String id = (raw['id'] ?? '').toString();
        if (id == 'openrouter/free' || id.endsWith(':free')) {
          return true;
        }
        final dynamic pricing = raw['pricing'];
        if (pricing is Map) {
          final String prompt = (pricing['prompt'] ?? '').toString().trim();
          final String completion = (pricing['completion'] ?? '')
              .toString()
              .trim();
          return _isZero(prompt) && _isZero(completion);
        }
        return false;
      case AiProviderPreset.onDevice:
        return true;
    }
  }

  static bool _isZero(String value) {
    if (value.isEmpty) {
      return false;
    }
    final double? parsed = double.tryParse(value);
    return parsed != null && parsed == 0;
  }

  int? _contextLength(Map<dynamic, dynamic> raw) {
    final List<dynamic> candidates = <dynamic>[
      raw['context_length'],
      raw['context_window'],
      raw['max_context_length'],
      raw['context'],
      if (raw['top_provider'] is Map)
        (raw['top_provider'] as Map)['context_length'],
    ];
    for (final dynamic candidate in candidates) {
      if (candidate is num) {
        return candidate.toInt();
      }
      if (candidate is String) {
        final int? parsed = int.tryParse(candidate);
        if (parsed != null) {
          return parsed;
        }
      }
    }
    return null;
  }

  String get _providerLabel => switch (preset) {
    AiProviderPreset.gemini => 'Gemini',
    AiProviderPreset.groq => 'Groq',
    AiProviderPreset.openrouter => 'OpenRouter',
    AiProviderPreset.custom => 'Ollama',
    AiProviderPreset.onDevice => 'On-Device',
  };

  void _pinOpenRouterFree(List<RemoteModelInfo> models) {
    models.removeWhere((RemoteModelInfo model) {
      return model.id == 'openrouter/free';
    });
    models.insert(
      0,
      const RemoteModelInfo(
        id: 'openrouter/free',
        name: 'OpenRouter Free Auto-Router',
        isFree: true,
        providerLabel: 'OpenRouter',
      ),
    );
  }

  Future<List<RemoteModelInfo>> _fetchCustom(String base) async {
    Object? lastError;
    try {
      final dynamic data = await _getJson('$base/models');
      final List<RemoteModelInfo> models = _parseOpenAiList(data);
      if (models.isNotEmpty) {
        return models;
      }
    } catch (error) {
      lastError = error;
    }

    // Ollama's native tag endpoint lives outside `/v1`.
    final String root = base.replaceAll(RegExp(r'/v1/?$'), '');
    try {
      final dynamic data = await _getJson('$root/api/tags');
      final List<RemoteModelInfo> models = _parseOllamaTags(data);
      if (models.isNotEmpty) {
        return models;
      }
    } catch (error) {
      lastError = error;
    }

    if (lastError is RemoteModelCatalogException) {
      throw lastError;
    }
    throw const RemoteModelCatalogException(
      'Could not fetch models from the local server.',
    );
  }
}
