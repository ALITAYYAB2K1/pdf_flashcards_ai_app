/// Persisted AI-engine settings for Folio.
///
/// Reads/writes API keys, base URL and model name to
/// `flutter_secure_storage` so credentials never appear in logs or prefs.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ai_generator/ai_provider.dart';

/// Holds the user's AI-engine selection and credentials.
class AiSettingsNotifier extends Notifier<AiSettings> {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  /// Set as soon as the user changes anything so a slow restore never
  /// overwrites a fresh choice.
  bool _dirty = false;

  @override
  AiSettings build() {
    unawaited(_restore());
    return const AiSettings(
      preset: AiProviderPreset.onDevice,
      apiKey: '',
      customBaseUrl: null,
      customModel: null,
    );
  }

  Future<void> _restore() async {
    try {
      final String? presetName = await _storage.read(key: 'ai_preset');
      final String apiKey = await _storage.read(key: 'ai_api_key') ?? '';
      final String? baseUrl = await _storage.read(key: 'ai_custom_base_url');
      final String? customModel = await _storage.read(key: 'ai_custom_model');
      final Map<AiProviderPreset, String> selected =
          <AiProviderPreset, String>{};
      for (final AiProviderPreset provider in AiProviderPreset.values) {
        final String? value = await _storage.read(
          key: 'ai_selected_model_${provider.name}',
        );
        if (value != null && value.trim().isNotEmpty) {
          selected[provider] = value.trim();
        }
      }
      if (_dirty) {
        return;
      }
      final AiProviderPreset preset = AiProviderPreset.values.firstWhere(
        (AiProviderPreset value) => value.name == presetName,
        orElse: () => AiProviderPreset.onDevice,
      );
      state = AiSettings(
        preset: preset,
        apiKey: apiKey,
        customBaseUrl: (baseUrl == null || baseUrl.trim().isEmpty)
            ? null
            : baseUrl,
        customModel: (customModel == null || customModel.trim().isEmpty)
            ? null
            : customModel,
        selectedModels: selected,
      );
    } catch (_) {
      // Secure storage may be unavailable on first launch; defaults are fine.
    }
  }

  /// Switches the active engine preset and persists it.
  Future<void> setPreset(AiProviderPreset preset) async {
    _dirty = true;
    final AiSettings current = state;
    final AiSettings next = current.copyWith(preset: preset);
    state = next;
    await _save(next);
  }

  /// Stores (or clears) the API key for the active external engine.
  Future<void> setApiKey(String apiKey) async {
    _dirty = true;
    final AiSettings next = state.copyWith(apiKey: apiKey.trim());
    state = next;
    await _save(next);
  }

  /// Sets a custom base URL (used by Custom / Local Ollama).
  Future<void> setCustomBaseUrl(String? baseUrl) async {
    _dirty = true;
    final AiSettings next = state.copyWith(customBaseUrl: baseUrl);
    state = next;
    await _save(next);
  }

  /// Sets a custom model name (used by Custom / Local Ollama).
  Future<void> setCustomModel(String? model) async {
    _dirty = true;
    final AiSettings next = state.copyWith(customModel: model);
    state = next;
    await _save(next);
  }

  /// Remembers the model picked from the live catalog for [provider].
  Future<void> setSelectedModel(
    AiProviderPreset provider,
    String modelId,
  ) async {
    _dirty = true;
    final Map<AiProviderPreset, String> selected = <AiProviderPreset, String>{
      ...state.selectedModels,
    };
    final String trimmed = modelId.trim();
    if (trimmed.isEmpty) {
      selected.remove(provider);
    } else {
      selected[provider] = trimmed;
    }
    final AiSettings next = state.copyWith(selectedModels: selected);
    state = next;
    await _save(next);
  }

  Future<void> _save(AiSettings settings) async {
    await _storage.write(key: 'ai_preset', value: settings.preset.name);
    await _storage.write(key: 'ai_api_key', value: settings.apiKey);
    await _storage.write(
      key: 'ai_custom_base_url',
      value: settings.customBaseUrl,
    );
    await _storage.write(key: 'ai_custom_model', value: settings.customModel);
    for (final AiProviderPreset provider in AiProviderPreset.values) {
      await _storage.write(
        key: 'ai_selected_model_${provider.name}',
        value: settings.selectedModels[provider],
      );
    }
  }
}

final aiSettingsProvider = NotifierProvider<AiSettingsNotifier, AiSettings>(
  AiSettingsNotifier.new,
);
