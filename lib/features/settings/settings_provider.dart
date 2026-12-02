/// Persisted AI-engine settings for Folio.
///
/// Reads/writes API keys, base URL and model name to
/// `flutter_secure_storage` so credentials never appear in logs or prefs.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ai_generator/ai_provider.dart';

/// Holds the user's AI-engine selection and credentials.
class AiSettingsNotifier extends Notifier<AiSettings> {
  AiSettingsNotifier();

  static const String _defaultModel = '';

  @override
  AiSettings build() {
    return const AiSettings(
      preset: AiProviderPreset.onDevice,
      apiKey: '',
      customBaseUrl: null,
      customModel: null,
    );
  }

  /// Switches the active engine preset and persists it.
  Future<void> setPreset(AiProviderPreset preset) async {
    final AiSettings current = state;
    final AiSettings next = current.copyWith(preset: preset);
    state = next;
    await _save(next);
  }

  /// Stores (or clears) the API key for the active external engine.
  Future<void> setApiKey(String apiKey) async {
    final AiSettings next = state.copyWith(apiKey: apiKey.trim());
    state = next;
    await _save(next);
  }

  /// Sets a custom base URL (used by Custom / Local Ollama).
  Future<void> setCustomBaseUrl(String? baseUrl) async {
    final AiSettings next = state.copyWith(customBaseUrl: baseUrl);
    state = next;
    await _save(next);
  }

  /// Sets a custom model name (used by Custom / Local Ollama).
  Future<void> setCustomModel(String? model) async {
    final AiSettings next = state.copyWith(customModel: model);
    state = next;
    await _save(next);
  }

  Future<void> _save(AiSettings settings) async {
    final FlutterSecureStorage storage = const FlutterSecureStorage();
    await storage.write(
      key: 'ai_preset',
      value: settings.preset.name,
    );
    await storage.write(key: 'ai_api_key', value: settings.apiKey);
    await storage.write(
      key: 'ai_custom_base_url',
      value: settings.customBaseUrl,
    );
    await storage.write(
      key: 'ai_custom_model',
      value: settings.customModel,
    );
  }
}

final aiSettingsProvider =
    NotifierProvider<AiSettingsNotifier, AiSettings>(AiSettingsNotifier.new);
