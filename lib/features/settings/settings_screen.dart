/// Settings & Free AI Engine screen.
///
/// Mirrors `screens/settings_free_ai_engine_1` (Paper) and
/// `screens/settings_free_ai_engine_2` (Archive) using only the two-colour
/// tonal palette. No login, no telemetry, no cloud.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/deck_backup_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/download_notification_service.dart';
import '../../core/utils/screen_keep_awake.dart';
import '../../core/widgets/folio_ui.dart';
import '../ai_generator/ai_provider.dart';
import '../ai_generator/local_model_manager.dart';
import '../ai_generator/remote_model_catalog.dart';
import '../library/library_controller.dart';
import 'settings_provider.dart';

/// Top-level entry: a bottom-sheet-sized settings page pushed onto the
/// library navigation stack.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final AiSettings settings = ref.watch(aiSettingsProvider);

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FolioSpacing.maxContentWidth,
            ),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                FolioSpacing.screen,
                6,
                FolioSpacing.screen,
                MediaQuery.paddingOf(context).bottom + 32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _SettingsHeader(colors: colors),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _PrivacyBanner(colors: colors),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _EngineSection(
                    colors: colors,
                    settings: settings,
                    onPresetChanged: (AiProviderPreset preset) async {
                      await ref
                          .read(aiSettingsProvider.notifier)
                          .setPreset(preset);
                    },
                  ),
                  const SizedBox(height: FolioSpacing.cardGap),
                  if (settings.preset == AiProviderPreset.onDevice)
                    const _LocalModelCard()
                  else
                    _ModelCard(colors: colors, preset: settings.preset),
                  const SizedBox(height: FolioSpacing.cardGap),
                  if (settings.preset.requiresApiKey)
                    _ApiKeyBox(
                      colors: colors,
                      settings: settings,
                      onKeyChanged: (String key) async {
                        await ref
                            .read(aiSettingsProvider.notifier)
                            .setApiKey(key);
                      },
                    ),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _AlgorithmSection(colors: colors),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _ExportSection(colors: colors),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _PaletteSection(colors: colors),
                  const SizedBox(height: 26),
                  const _VersionStamp(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ header

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: 'Back to Library',
          icon: const Icon(Icons.arrow_back, size: 20),
          color: colors.inkSecondary,
          visualDensity: VisualDensity.compact,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Settings & Engines',
                style: text.headlineMedium?.copyWith(
                  fontFamily: AppTheme.serifFamily,
                  fontWeight: FontWeight.w500,
                  height: 1.05,
                  color: colors.inkPrimary,
                ),
              ),
              const Eyebrow('Local Sanctuary', letterSpacing: 2),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.accentTint,
            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            border: Border.all(
              color: colors.accentPrimary.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.accentPrimary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '100% Local',
                style: text.labelSmall?.copyWith(
                  color: colors.accentOnTint,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ privacy banner

class _PrivacyBanner extends StatelessWidget {
  const _PrivacyBanner({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return FolioCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.lock_outline,
              size: 20,
              color: colors.accentOnTint,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Private & Offline by Design',
                  style: text.labelLarge?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Folio requires no login, telemetry, or remote user '
                  'accounts. Your decks, schedules and review logs reside on '
                  'this device and never leave it unless you invoke an '
                  'external AI API.',
                  style: text.bodySmall?.copyWith(
                    color: colors.inkSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- engine selection

class _EngineSection extends ConsumerWidget {
  const _EngineSection({
    required this.colors,
    required this.settings,
    required this.onPresetChanged,
  });

  final AppColors colors;
  final AiSettings settings;
  final ValueChanged<AiProviderPreset> onPresetChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Eyebrow('Inference Architecture', letterSpacing: 1),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: colors.accentTint,
                borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                border: Border.all(
                  color: colors.accentPrimary.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                'Local-First',
                style: text.labelSmall?.copyWith(
                  color: colors.accentOnTint,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...AiProviderPreset.values.map(
          (AiProviderPreset preset) => _EngineOption(
            preset: preset,
            selected: settings.preset == preset,
            onTap: () => onPresetChanged(preset),
          ),
        ),
      ],
    );
  }
}

class _EngineOption extends StatelessWidget {
  const _EngineOption({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AiProviderPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool readyNeeded = preset.requiresApiKey;

    return PressableScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentTint
              : (preset == AiProviderPreset.onDevice
                    ? colors.accentTint.withValues(alpha: 0.15)
                    : colors.surfaceCard),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? colors.accentPrimary
                : (preset == AiProviderPreset.onDevice
                      ? colors.accentPrimary.withValues(alpha: 0.35)
                      : colors.borderHairline),
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: selected ? colors.accentPrimary : colors.bgPrimary,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: selected
                      ? colors.accentPrimary
                      : colors.borderHairline,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_circle,
                      size: 10,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          preset.label,
                          style: text.labelLarge?.copyWith(
                            color: colors.inkPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (preset == AiProviderPreset.onDevice)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentPrimary,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Private',
                            style: TextStyle(
                              color: Colors.transparent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preset.subtitle,
                    style: text.bodySmall?.copyWith(
                      color: colors.inkSecondary,
                      height: 1.3,
                    ),
                  ),
                  if (readyNeeded && !selected)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'API key required',
                        style: text.labelSmall?.copyWith(
                          color: colors.accentDeep,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
              color: selected ? colors.accentPrimary : colors.inkSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- model card

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.colors, required this.preset});

  final AppColors colors;
  final AiProviderPreset preset;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    return FolioCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.memory, size: 20, color: colors.accentPrimary),
              const SizedBox(width: 8),
              Text(
                'Active In-Browser Engine',
                style: text.labelLarge?.copyWith(
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  border: Border.all(
                    color: colors.accentPrimary.withValues(alpha: 0.3),
                  ),
                ),
                child: const Text(
                  'Downloaded & Ready',
                  style: TextStyle(
                    color: Colors.transparent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Qwen3-1.7B-Instruct',
                      style: text.labelLarge?.copyWith(
                        color: colors.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    PillTag(
                      label: '4-bit GGUF',
                      tone: PillTone.neutral,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      style: text.labelSmall,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '1.2 GB disk buffer · Fits safely in 6 GB RAM · Runs '
                  'completely offline through WebGPU shaders without leaving '
                  'user cache.',
                  style: text.bodySmall?.copyWith(
                    color: colors.inkSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Icon(Icons.storage, size: 16, color: colors.inkSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'IndexedDB Cached',
                        style: text.labelSmall?.copyWith(
                          color: colors.inkSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: const Text(
                                'Model cache cleared (offline mode reset).',
                              ),
                              backgroundColor: colors.surfaceElevated,
                            ),
                          );
                      },
                      child: Text(
                        'Delete Model Cache',
                        style: text.labelSmall?.copyWith(
                          color: colors.accentDeep,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------ local model card

class _LocalModelCard extends ConsumerStatefulWidget {
  const _LocalModelCard();

  @override
  ConsumerState<_LocalModelCard> createState() => _LocalModelCardState();
}

class _LocalModelCardState extends ConsumerState<_LocalModelCard> {
  final Set<String> _downloaded = <String>{};
  final Map<String, int> _downloadedSizes = <String, int>{};
  final Map<String, int> _partials = <String, int>{};
  String? _downloadingId;
  CancelToken? _cancelToken;
  double _progress = 0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  bool _checking = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refreshDownloaded();
  }

  Future<void> _refreshDownloaded() async {
    final LocalModelManager manager = ref.read(localModelManagerProvider);
    final Set<String> downloaded = <String>{};
    final Map<String, int> sizes = <String, int>{};
    final Map<String, int> partials = <String, int>{};
    for (final LocalModelInfo model in LocalModelInfo.curated) {
      final int saved = await manager.downloadedBytes(model);
      if (saved > 0) {
        downloaded.add(model.id);
        sizes[model.id] = saved;
      }
      final int partial = await manager.partialBytes(model);
      if (partial > 0) {
        partials[model.id] = partial;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _downloaded
        ..clear()
        ..addAll(downloaded);
      _downloadedSizes
        ..clear()
        ..addAll(sizes);
      _partials
        ..clear()
        ..addAll(partials);
      _checking = false;
    });
  }

  Future<void> _download(LocalModelInfo model, int notificationId) async {
    if (_downloadingId != null) {
      return;
    }
    final LocalModelManager manager = ref.read(localModelManagerProvider);
    final int alreadySaved =
        _partials[model.id] ?? await manager.partialBytes(model);
    final CancelToken token = CancelToken();
    setState(() {
      _downloadingId = model.id;
      _cancelToken = token;
      _progress = alreadySaved <= 0 ? 0 : alreadySaved / model.approxBytes;
      _receivedBytes = alreadySaved;
      _totalBytes = model.approxBytes;
      _error = null;
    });

    await ScreenKeepAwake.setEnabled(true);
    unawaited(
      DownloadNotificationService.showProgress(
        id: notificationId,
        title: alreadySaved > 0
            ? 'Resuming ${model.displayName}'
            : 'Downloading ${model.displayName}',
        body: alreadySaved > 0
            ? '${_formatBytes(alreadySaved)} of ${model.sizeLabel} saved'
            : 'Preparing download…',
        progress: _toPermille(alreadySaved / model.approxBytes),
        max: 1000,
        indeterminate: alreadySaved <= 0,
      ),
    );

    try {
      await manager.download(
        model,
        cancelToken: token,
        onProgress: (int received, int total) {
          if (!mounted || _downloadingId != model.id) {
            return;
          }
          final int denominator = total > 0 ? total : model.approxBytes;
          final double next = denominator <= 0 ? 0 : received / denominator;
          setState(() {
            _receivedBytes = received;
            _totalBytes = denominator;
            _progress = next.clamp(0.0, 1.0).toDouble();
          });
          unawaited(
            DownloadNotificationService.showProgress(
              id: notificationId,
              title: 'Downloading ${model.displayName}',
              body: '${_formatBytes(received)} of ${_formatBytes(denominator)}',
              progress: _toPermille(next),
              max: 1000,
            ),
          );
        },
      );
      if (!mounted) {
        return;
      }
      final int finalBytes = await manager.downloadedBytes(model);
      setState(() {
        _downloaded.add(model.id);
        if (finalBytes > 0) {
          _downloadedSizes[model.id] = finalBytes;
        }
        _partials.remove(model.id);
        _progress = 1;
        _receivedBytes = finalBytes;
        _totalBytes = finalBytes;
      });
      unawaited(
        DownloadNotificationService.complete(
          id: notificationId,
          title: '${model.displayName} ready',
          body: 'Offline flashcard generation is available.',
        ),
      );
      _showSnack('${model.displayName} is ready for offline generation.');
    } on DioException catch (error) {
      if (!mounted) {
        return;
      }
      if (CancelToken.isCancel(error)) {
        final int saved = await manager.partialBytes(model);
        if (!mounted) {
          return;
        }
        setState(() {
          if (saved > 0) {
            _partials[model.id] = saved;
          } else {
            _partials.remove(model.id);
          }
          _receivedBytes = saved;
          _progress = saved <= 0 ? 0 : saved / model.approxBytes;
        });
        unawaited(
          DownloadNotificationService.complete(
            id: notificationId,
            title: 'Download paused',
            body:
                '${model.displayName}: ${_formatBytes(saved)} of '
                '${model.sizeLabel} saved. Tap Resume in Folio.',
          ),
        );
        _showSnack(
          'Paused — ${_formatBytes(saved)} saved. Tap Resume to continue.',
        );
      } else {
        await _handleFailure(
          model,
          error.message ?? error.toString(),
          notificationId,
        );
      }
    } on LocalModelDownloadException catch (error) {
      if (!mounted) {
        return;
      }
      await _handleFailure(model, error.message, notificationId);
    } catch (error) {
      if (!mounted) {
        return;
      }
      await _handleFailure(
        model,
        'Could not download ${model.displayName}: $error',
        notificationId,
      );
    } finally {
      await ScreenKeepAwake.setEnabled(false);
      if (mounted) {
        setState(() {
          _downloadingId = null;
          _cancelToken = null;
        });
      }
    }
  }

  Future<void> _handleFailure(
    LocalModelInfo model,
    String message,
    int notificationId,
  ) async {
    final int saved = await ref
        .read(localModelManagerProvider)
        .partialBytes(model);
    if (!mounted) {
      return;
    }
    setState(() {
      _error = message;
      _receivedBytes = saved;
      if (saved > 0) {
        _partials[model.id] = saved;
        _progress = saved / model.approxBytes;
      } else {
        _partials.remove(model.id);
        _progress = 0;
      }
    });
    unawaited(
      DownloadNotificationService.complete(
        id: notificationId,
        title: 'Download interrupted',
        body: saved > 0
            ? '${model.displayName}: ${_formatBytes(saved)} saved. '
                  'Tap Resume in Folio.'
            : '${model.displayName}: $message',
      ),
    );
    _showSnack(message);
  }

  Future<void> _delete(LocalModelInfo model, {int? notificationId}) async {
    setState(() => _error = null);
    try {
      await ref.read(localModelManagerProvider).delete(model);
      if (notificationId != null) {
        unawaited(DownloadNotificationService.cancel(notificationId));
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _downloaded.remove(model.id);
        _downloadedSizes.remove(model.id);
        _partials.remove(model.id);
        _progress = 0;
        _receivedBytes = 0;
        _totalBytes = 0;
      });
      _showSnack('${model.displayName} removed from this device.');
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not delete ${model.displayName} from storage.';
        });
      }
    }
  }

  void _pauseDownload() {
    final CancelToken? token = _cancelToken;
    if (token == null || token.isCancelled) {
      return;
    }
    // The partial file is intentionally kept so Resume can continue from it.
    token.cancel('Download paused');
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: context.colors.surfaceElevated,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final List<LocalModelInfo> models = LocalModelInfo.curated;
    final LocalModelInfo selected = ref.watch(selectedLocalModelProvider);

    return FolioCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.memory, size: 20, color: colors.accentPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Offline GGUF Models',
                  style: text.labelLarge?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              PillTag(
                label: '6 GB Safe',
                tone: PillTone.tint,
                style: text.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Download one model once. Flashcard generation then runs fully on '
            'this device with no account or API key.',
            style: text.bodySmall?.copyWith(
              color: colors.inkSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          if (_checking)
            Text(
              'Checking local storage…',
              style: text.bodySmall?.copyWith(color: colors.inkSecondary),
            )
          else
            for (int index = 0; index < models.length; index++) ...<Widget>[
              _LocalModelOption(
                colors: colors,
                text: text,
                model: models[index],
                selected: selected.id == models[index].id,
                downloaded: _downloaded.contains(models[index].id),
                downloadedBytes: _downloadedSizes[models[index].id] ?? 0,
                downloading: _downloadingId == models[index].id,
                partialBytes: _partials[models[index].id] ?? 0,
                progress: _progress,
                receivedBytes: _receivedBytes,
                totalBytes: _totalBytes,
                onSelect: () => ref
                    .read(selectedLocalModelProvider.notifier)
                    .select(models[index]),
                onDownload: () => _download(models[index], 1000 + index),
                onPause: _pauseDownload,
                onDiscard: () =>
                    _delete(models[index], notificationId: 1000 + index),
                onDelete: () =>
                    _delete(models[index], notificationId: 1000 + index),
              ),
              if (index != models.length - 1) const SizedBox(height: 10),
            ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.accentDeep, width: 2),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.error_outline, size: 18, color: colors.accentDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: text.bodySmall?.copyWith(
                        color: colors.inkPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LocalModelOption extends StatelessWidget {
  const _LocalModelOption({
    required this.colors,
    required this.text,
    required this.model,
    required this.selected,
    required this.downloaded,
    required this.downloadedBytes,
    required this.downloading,
    required this.partialBytes,
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    required this.onSelect,
    required this.onDownload,
    required this.onPause,
    required this.onDiscard,
    required this.onDelete,
  });

  final AppColors colors;
  final TextTheme text;
  final LocalModelInfo model;
  final bool selected;
  final bool downloaded;
  final int downloadedBytes;
  final bool downloading;
  final int partialBytes;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final VoidCallback onSelect;
  final VoidCallback onDownload;
  final VoidCallback onPause;
  final VoidCallback onDiscard;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final String pillLabel = downloaded
        ? 'Ready'
        : (partialBytes > 0 && !downloading ? 'Paused' : model.sizeLabel);
    final PillTone pillTone = downloaded || partialBytes > 0
        ? PillTone.tint
        : PillTone.neutral;

    return PressableScale(
      onTap: onSelect,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentTint.withValues(alpha: 0.4)
              : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colors.accentPrimary : colors.borderHairline,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_off,
                  size: 18,
                  color: selected ? colors.accentPrimary : colors.inkSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    model.displayName,
                    style: text.labelLarge?.copyWith(
                      color: colors.inkPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                PillTag(
                  label: pillLabel,
                  tone: pillTone,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  style: text.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                model.description,
                style: text.bodySmall?.copyWith(
                  color: colors.inkSecondary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (downloading) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: TonalProgressBar(
                              value: progress,
                              height: 6,
                              trackColor: colors.bgPrimary,
                              fillColor: colors.accentPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(progress * 100).round()}%',
                          style: text.labelSmall?.copyWith(
                            color: colors.inkSecondary,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${_formatBytes(receivedBytes)} of '
                            '${_formatBytes(totalBytes)}',
                            style: text.labelSmall?.copyWith(
                              color: colors.inkSecondary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: onPause,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            'Pause',
                            style: text.labelSmall?.copyWith(
                              color: colors.accentDeep,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (downloaded) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.check_circle_outline,
                          size: 15,
                          color: colors.accentPrimary,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            downloadedBytes > 0
                                ? 'Ready · ${_formatBytes(downloadedBytes)} '
                                      'on disk'
                                : 'Ready offline',
                            style: text.labelSmall?.copyWith(
                              color: colors.accentOnTint,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: onDelete,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            'Delete',
                            style: text.labelSmall?.copyWith(
                              color: colors.accentDeep,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (partialBytes > 0) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.pause_circle_outline,
                          size: 15,
                          color: colors.accentDeep,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '${_formatBytes(partialBytes)} of '
                            '${model.sizeLabel} saved',
                            style: text.labelSmall?.copyWith(
                              color: colors.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        FilledButton(
                          onPressed: onDownload,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.accentPrimary,
                            foregroundColor: colors.onAccent,
                            elevation: 0,
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text('Resume'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: onDiscard,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            'Discard',
                            style: text.labelSmall?.copyWith(
                              color: colors.accentDeep,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${model.sizeLabel} download',
                            style: text.labelSmall?.copyWith(
                              color: colors.inkSecondary,
                            ),
                          ),
                        ),
                        FilledButton(
                          onPressed: onDownload,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.accentPrimary,
                            foregroundColor: colors.onAccent,
                            elevation: 0,
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text('Download (${model.sizeLabel})'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Formats a byte count as a compact `MB`/`GB` label.
String _formatBytes(int bytes) {
  if (bytes <= 0) {
    return '0 MB';
  }
  final double megabytes = bytes / (1024 * 1024);
  if (megabytes >= 1024) {
    return '${(megabytes / 1024).toStringAsFixed(2)} GB';
  }
  if (megabytes >= 100) {
    return '${megabytes.toStringAsFixed(0)} MB';
  }
  return '${megabytes.toStringAsFixed(1)} MB';
}

/// Converts a `0..1` fraction into a `0..1000` notification progress value.
int _toPermille(double fraction) =>
    (fraction * 1000).round().clamp(0, 1000).toInt();

// ------------------------------------------------------------------ api key

class _ApiKeyBox extends ConsumerStatefulWidget {
  const _ApiKeyBox({
    required this.colors,
    required this.settings,
    required this.onKeyChanged,
  });

  final AppColors colors;
  final AiSettings settings;
  final ValueChanged<String> onKeyChanged;

  @override
  ConsumerState<_ApiKeyBox> createState() => _ApiKeyBoxState();
}

class _ApiKeyBoxState extends ConsumerState<_ApiKeyBox> {
  late final TextEditingController _controller;
  late final TextEditingController _baseUrlController;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.settings.apiKey);
    _baseUrlController = TextEditingController(
      text: widget.settings.customBaseUrl ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant _ApiKeyBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String saved = widget.settings.apiKey;
    if (saved != oldWidget.settings.apiKey && saved != _controller.text) {
      // Restored from secure storage or changed elsewhere; keep the caret at
      // the end instead of letting the field rewind on every rebuild.
      _controller.value = TextEditingValue(
        text: saved,
        selection: TextSelection.collapsed(offset: saved.length),
      );
    }
    final String savedUrl = widget.settings.customBaseUrl ?? '';
    if (savedUrl != (oldWidget.settings.customBaseUrl ?? '') &&
        savedUrl != _baseUrlController.text) {
      _baseUrlController.value = TextEditingValue(
        text: savedUrl,
        selection: TextSelection.collapsed(offset: savedUrl.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _baseUrlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = widget.colors;
    final AiSettings settings = widget.settings;
    final TextTheme text = Theme.of(context).textTheme;
    final bool obscured = ref.watch(_obscureKeyProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.vpn_key, size: 20, color: colors.accentPrimary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'External Provider Keys',
                style: text.labelLarge?.copyWith(
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Stored strictly in the local encrypted keychain.',
          style: text.bodySmall?.copyWith(color: colors.inkSecondary),
        ),
        const SizedBox(height: 10),
        if (settings.preset == AiProviderPreset.custom) ...<Widget>[
          TextField(
            controller: _baseUrlController,
            onChanged: (String value) {
              ref
                  .read(aiSettingsProvider.notifier)
                  .setCustomBaseUrl(value.trim().isEmpty ? null : value.trim());
            },
            keyboardType: TextInputType.url,
            style: text.bodyMedium?.copyWith(
              color: colors.inkPrimary,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              hintText: 'http://localhost:11434/v1',
              hintStyle: text.bodyMedium?.copyWith(
                color: colors.inkSecondary,
                fontFamily: 'monospace',
              ),
              filled: true,
              fillColor: colors.surfaceCard,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.borderHairline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.borderHairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.accentPrimary),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                onChanged: widget.onKeyChanged,
                controller: _controller,
                obscureText: obscured,
                style: text.bodyMedium?.copyWith(
                  color: colors.inkPrimary,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  hintText: settings.preset == AiProviderPreset.custom
                      ? 'Optional API token (blank for local Ollama)...'
                      : 'Paste external API token...',
                  hintStyle: text.bodyMedium?.copyWith(
                    color: colors.inkSecondary,
                    fontFamily: 'monospace',
                  ),
                  filled: true,
                  fillColor: colors.surfaceCard,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.borderHairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.borderHairline),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.accentPrimary),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscured ? Icons.visibility_off : Icons.visibility,
                      size: 18,
                      color: colors.inkSecondary,
                    ),
                    onPressed: () =>
                        ref.read(_obscureKeyProvider.notifier).state =
                            !obscured,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (settings.preset != AiProviderPreset.custom)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                final String url = switch (settings.preset) {
                  AiProviderPreset.gemini => 'https://aistudio.google.com/apikey',
                  AiProviderPreset.groq => 'https://console.groq.com/keys',
                  AiProviderPreset.openrouter => 'https://openrouter.ai/keys',
                  AiProviderPreset.custom || AiProviderPreset.onDevice => '',
                };
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text('Get a free key at $url'),
                      backgroundColor: colors.surfaceElevated,
                    ),
                  );
              },
              child: Text(
                'Get free API key',
                style: text.labelSmall?.copyWith(
                  color: colors.accentPrimary,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        _ModelCatalogPanel(colors: colors, settings: settings),
      ],
    );
  }
}

// ------------------------------------------------------- model catalog panel

class _ModelCatalogPanel extends ConsumerStatefulWidget {
  const _ModelCatalogPanel({required this.colors, required this.settings});

  final AppColors colors;
  final AiSettings settings;

  @override
  ConsumerState<_ModelCatalogPanel> createState() => _ModelCatalogPanelState();
}

class _ModelCatalogPanelState extends ConsumerState<_ModelCatalogPanel> {
  List<RemoteModelInfo> _models = const <RemoteModelInfo>[];
  bool _fetching = false;
  String? _error;
  Timer? _debounce;
  int _requestId = 0;

  AiSettings get _settings => widget.settings;

  @override
  void initState() {
    super.initState();
    if (_canFetch) {
      _scheduleFetch();
    }
  }

  @override
  void didUpdateWidget(covariant _ModelCatalogPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool presetChanged =
        oldWidget.settings.preset != widget.settings.preset;
    final bool keyChanged = oldWidget.settings.apiKey != widget.settings.apiKey;
    final bool baseChanged =
        oldWidget.settings.customBaseUrl != widget.settings.customBaseUrl;
    if (presetChanged || baseChanged) {
      _models = const <RemoteModelInfo>[];
      _error = null;
    }
    if ((presetChanged || keyChanged || baseChanged) && _canFetch) {
      _scheduleFetch();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  bool get _canFetch {
    if (!_settings.preset.isHttp) {
      return false;
    }
    if (_settings.preset == AiProviderPreset.custom) {
      return (_settings.customBaseUrl ?? '').trim().isNotEmpty;
    }
    if (_settings.preset == AiProviderPreset.openrouter) {
      return true;
    }
    return _settings.apiKey.trim().length >= 8;
  }

  String get _activeModel {
    final String selected = _settings.selectedModelFor(_settings.preset) ?? '';
    if (selected.isNotEmpty) {
      return selected;
    }
    if (_settings.preset == AiProviderPreset.custom) {
      return (_settings.customModel ?? '').trim();
    }
    return _settings.preset.defaultModel;
  }

  void _scheduleFetch() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        _fetchModels();
      }
    });
  }

  RemoteModelCatalogService _catalog() {
    return RemoteModelCatalogService(
      preset: _settings.preset,
      customBaseUrl: _settings.customBaseUrl,
      apiKey: _settings.apiKey,
    );
  }

  Future<void> _fetchModels() async {
    if (!_canFetch || _fetching) {
      return;
    }
    final int requestId = ++_requestId;
    setState(() {
      _fetching = true;
      _error = null;
    });
    try {
      final List<RemoteModelInfo> models = await _catalog().fetchModels();
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _models = models;
        _fetching = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _fetching = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _testAndFetch() async {
    if (_fetching) {
      return;
    }
    setState(() {
      _fetching = true;
      _error = null;
    });
    final bool skipChatHandshake =
        _settings.preset == AiProviderPreset.custom && _activeModel.isEmpty;
    if (!skipChatHandshake) {
      final FlashcardAiEngine engine = AiEngineFactory.forPreset(
        preset: _settings.preset,
        customBaseUrl: _settings.customBaseUrl,
        customModel: _settings.customModel,
        selectedModelId: _settings.selectedModelFor(_settings.preset),
        apiKey: _settings.apiKey,
      );
      try {
        if (engine is OpenAiCompatibleEngine) {
          await engine.verifyConnection();
        } else {
          final bool ok = await engine.testConnection();
          if (!ok) {
            throw const AiRequestException(
              'Handshake failed — check your key and base URL.',
            );
          }
        }
      } catch (error) {
        if (!mounted) {
          return;
        }
        final String message = error.toString();
        setState(() {
          _fetching = false;
          _error = message;
        });
        _showSnack(message);
        return;
      }
      if (!mounted) {
        return;
      }
    }
    try {
      final List<RemoteModelInfo> models = await _catalog().fetchModels();
      if (!mounted) {
        return;
      }
      setState(() {
        _fetching = false;
        _models = models;
        _error = models.isEmpty
            ? 'Connected, but no models were returned.'
            : null;
      });
      _showSnack(
        models.isEmpty
            ? 'Connected, but no models were returned.'
            : 'Connected — ${models.length} models available.',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _fetching = false;
        _error = error.toString();
      });
      _showSnack(error.toString());
    }
  }

  Future<void> _openPicker() async {
    if (_models.isEmpty && _canFetch) {
      await _fetchModels();
    }
    if (!mounted) {
      return;
    }
    if (_models.isEmpty) {
      _showSnack(
        _error ?? 'No models loaded yet. Tap Test Connection & Fetch Models.',
      );
      return;
    }
    final RemoteModelInfo? chosen = await showModalBottomSheet<RemoteModelInfo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return _ModelPickerSheet(
          models: _models,
          selectedId: _activeModel,
          initialFreeOnly: _settings.preset == AiProviderPreset.openrouter,
        );
      },
    );
    if (chosen == null || !mounted) {
      return;
    }
    await ref
        .read(aiSettingsProvider.notifier)
        .setSelectedModel(_settings.preset, chosen.id);
    if (!mounted) {
      return;
    }
    _showSnack('Selected ${chosen.name}.');
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: context.colors.surfaceElevated,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = widget.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final int available = _models.length;
    final String buttonLabel = _fetching
        ? 'Fetching models…'
        : available > 0
        ? 'Choose Model ($available available)'
        : 'Choose Model';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _fetching ? null : _testAndFetch,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accentPrimary,
              foregroundColor: colors.onAccent,
              disabledBackgroundColor: colors.surfaceElevated,
              disabledForegroundColor: colors.inkSecondary,
              elevation: 0,
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(_fetching ? Icons.hourglass_top : Icons.sync, size: 16),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _fetching ? 'Fetching…' : 'Test Connection & Fetch Models',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.memory, size: 16, color: colors.accentPrimary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Model Selector',
                      style: text.labelMedium?.copyWith(
                        color: colors.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (available > 0)
                    PillTag(
                      label: '$available',
                      tone: PillTone.tint,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      style: text.labelSmall,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _activeModel.isEmpty ? 'No model selected' : _activeModel,
                style: text.bodySmall?.copyWith(
                  color: colors.inkPrimary,
                  fontFamily: 'monospace',
                  height: 1.35,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.error_outline,
                      size: 16,
                      color: colors.accentDeep,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: text.bodySmall?.copyWith(
                          color: colors.inkPrimary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      onPressed: _openPicker,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accentPrimary,
                        foregroundColor: colors.onAccent,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        buttonLabel,
                        style: text.labelMedium?.copyWith(
                          color: colors.onAccent,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: _canFetch && !_fetching ? _fetchModels : null,
                    tooltip: 'Refresh models',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.refresh,
                      size: 18,
                      color: _canFetch && !_fetching
                          ? colors.accentPrimary
                          : colors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ model picker

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({
    required this.models,
    required this.selectedId,
    required this.initialFreeOnly,
  });

  final List<RemoteModelInfo> models;
  final String selectedId;
  final bool initialFreeOnly;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  final TextEditingController _search = TextEditingController();
  late bool _freeOnly;

  @override
  void initState() {
    super.initState();
    _freeOnly = widget.initialFreeOnly;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<RemoteModelInfo> get _filtered {
    final String query = _search.text.trim().toLowerCase();
    return widget.models
        .where((RemoteModelInfo model) {
          if (_freeOnly && !model.isFree) {
            return false;
          }
          if (query.isEmpty) {
            return true;
          }
          return model.name.toLowerCase().contains(query) ||
              model.id.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final List<RemoteModelInfo> filtered = _filtered;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.82,
      child: Container(
        decoration: BoxDecoration(
          color: colors.bgPrimary,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: colors.borderHairline),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 3,
                decoration: BoxDecoration(
                  color: colors.borderHairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'Choose a Model',
                            style: text.headlineSmall?.copyWith(
                              fontFamily: AppTheme.serifFamily,
                              color: colors.inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${widget.models.length} models from the live catalog',
                            style: text.bodySmall?.copyWith(
                              color: colors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                      icon: const Icon(Icons.close, size: 20),
                      color: colors.inkSecondary,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  style: text.bodyMedium?.copyWith(color: colors.inkPrimary),
                  decoration: InputDecoration(
                    hintText: 'Search by name or model ID…',
                    hintStyle: text.bodyMedium?.copyWith(
                      color: colors.inkSecondary,
                    ),
                    filled: true,
                    fillColor: colors.surfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 18,
                      color: colors.inkSecondary,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                            icon: Icon(
                              Icons.close,
                              size: 16,
                              color: colors.inkSecondary,
                            ),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colors.borderHairline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colors.borderHairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colors.accentPrimary),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Row(
                  children: <Widget>[
                    FilterChip(
                      selected: _freeOnly,
                      onSelected: (bool value) =>
                          setState(() => _freeOnly = value),
                      label: Text(
                        'Free Models Only',
                        style: text.labelSmall?.copyWith(
                          color: _freeOnly
                              ? colors.accentOnTint
                              : colors.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      selectedColor: colors.accentTint,
                      backgroundColor: colors.surfaceElevated,
                      checkmarkColor: colors.accentPrimary,
                      side: BorderSide(
                        color: _freeOnly
                            ? colors.accentPrimary
                            : colors.borderHairline,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    const Spacer(),
                    Text(
                      '${filtered.length} shown',
                      style: text.labelSmall?.copyWith(
                        color: colors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const HairlineDivider(),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.search_off,
                                size: 32,
                                color: colors.inkSecondary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No models match your filters.',
                                style: text.bodySmall?.copyWith(
                                  color: colors.inkSecondary,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (BuildContext context, int index) {
                          final RemoteModelInfo model = filtered[index];
                          return _ModelTile(
                            colors: colors,
                            text: text,
                            model: model,
                            selected: model.id == widget.selectedId,
                            onTap: () => Navigator.of(context).pop(model),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.colors,
    required this.text,
    required this.model,
    required this.selected,
    required this.onTap,
  });

  final AppColors colors;
  final TextTheme text;
  final RemoteModelInfo model;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.995,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentTint.withValues(alpha: 0.55)
              : colors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colors.accentPrimary : colors.borderHairline,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              selected ? Icons.check_circle : Icons.radio_button_off,
              size: 18,
              color: selected ? colors.accentPrimary : colors.inkSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          model.name,
                          style: text.labelLarge?.copyWith(
                            color: colors.inkPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (model.isFree) ...<Widget>[
                        const SizedBox(width: 6),
                        PillTag(
                          label: 'FREE',
                          tone: PillTone.tint,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          style: text.labelSmall,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    model.id,
                    style: text.bodySmall?.copyWith(
                      color: colors.inkSecondary,
                      fontFamily: 'monospace',
                      height: 1.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: <Widget>[
                      PillTag(
                        label: model.providerLabel,
                        tone: PillTone.neutral,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        style: text.labelSmall,
                      ),
                      if (model.contextLabel != null)
                        PillTag(
                          label: model.contextLabel!,
                          tone: PillTone.neutral,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          style: text.labelSmall,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final _obscureKeyProvider = StateProvider<bool>((_) => true);

// -------------------------------------------------------- algorithm section

class _AlgorithmSection extends StatelessWidget {
  const _AlgorithmSection({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.auto_awesome, size: 20, color: colors.accentPrimary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Spaced Repetition Algorithm',
                style: text.labelLarge?.copyWith(
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Free Spaced Repetition Scheduler (replaces legacy SM-2).',
          style: text.bodySmall?.copyWith(color: colors.inkSecondary),
        ),
        const SizedBox(height: 10),
        FolioCard(
          padding: const EdgeInsets.all(12),
          color: colors.surfaceElevated,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'FSRS v5 Engine',
                      style: text.labelMedium?.copyWith(
                        color: colors.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Free Spaced Repetition Scheduler (replaces legacy SM-2).',
                      style: text.bodySmall?.copyWith(
                        color: colors.inkSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.85,
                child: Checkbox(
                  value: true,
                  onChanged: null,
                  activeColor: colors.accentPrimary,
                  checkColor: colors.onAccent,
                  side: const BorderSide(color: Colors.transparent),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _ThresholdRow(colors: colors, text: text),
      ],
    );
  }
}

class _ThresholdRow extends StatelessWidget {
  const _ThresholdRow({required this.colors, required this.text});

  final AppColors colors;
  final TextTheme text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              'Daily Review Threshold',
              style: text.bodySmall?.copyWith(color: colors.inkPrimary),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.accentTint,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '50 cards',
                style: text.labelSmall?.copyWith(
                  color: colors.accentOnTint,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TonalProgressBar(
            value: 0.5,
            height: 6,
            trackColor: colors.surfaceElevated,
            fillColor: colors.accentPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              '10 (Gentle)',
              style: text.labelSmall?.copyWith(color: colors.inkSecondary),
            ),
            Text(
              '50 (Balanced)',
              style: text.labelSmall?.copyWith(color: colors.inkSecondary),
            ),
            Text(
              '120+ (Intensive)',
              style: text.labelSmall?.copyWith(color: colors.inkSecondary),
            ),
          ],
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- export

class _ExportSection extends ConsumerWidget {
  const _ExportSection({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Eyebrow('Open Study Data', letterSpacing: 1),
            const Spacer(),
            Text(
              'Your Ownership',
              style: text.labelSmall?.copyWith(color: colors.inkSecondary),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ExportRow(
          icon: Icons.code,
          label: 'Export All Decks as JSON',
          onTap: () => _exportJson(context, ref),
        ),
        _ExportRow(
          icon: Icons.swap_horiz,
          label: 'Export to Anki (.apkg / CSV)',
          onTap: () => _exportPlaceholder(context, 'csv'),
        ),
        _ExportRow(
          icon: Icons.backup,
          label: 'Snapshot SQLite Database',
          onTap: () => _exportPlaceholder(context, 'snapshot'),
        ),
        const SizedBox(height: 8),
        _ImportRow(onTap: () => _importJson(context, ref)),
        const SizedBox(height: 6),
        Text(
          'JSON backups include every card and its FSRS scheduling state. '
          'Restoring is fully offline and never touches a server.',
          style: text.labelSmall?.copyWith(
            color: colors.inkSecondary,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  Future<void> _exportJson(BuildContext context, WidgetRef ref) async {
    try {
      final int decks = await const DeckBackupService().shareExport();
      if (!context.mounted) {
        return;
      }
      _backupSnack(
        context,
        decks == 0
            ? 'There are no decks to export yet.'
            : 'Shared $decks ${decks == 1 ? 'deck' : 'decks'} as JSON.',
      );
    } catch (_) {
      if (!context.mounted) {
        return;
      }
      _backupSnack(context, 'Could not export the JSON backup.');
    }
  }

  Future<void> _importJson(BuildContext context, WidgetRef ref) async {
    try {
      final BackupImportResult? result = await const DeckBackupService()
          .importFromPicker();
      if (result == null) {
        return;
      }
      await ref.read(libraryControllerProvider.notifier).refresh();
      if (!context.mounted) {
        return;
      }
      _backupSnack(
        context,
        'Restored ${result.decks} '
        '${result.decks == 1 ? 'deck' : 'decks'} and ${result.cards} '
        '${result.cards == 1 ? 'card' : 'cards'}.',
      );
    } on BackupFormatException catch (error) {
      if (!context.mounted) {
        return;
      }
      _backupSnack(context, error.message);
    } catch (_) {
      if (!context.mounted) {
        return;
      }
      _backupSnack(context, 'Could not restore that JSON backup.');
    }
  }

  void _exportPlaceholder(BuildContext context, String format) {
    _backupSnack(context, '$format export prepared (Stage 2 scaffolding).');
  }

  void _backupSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: context.colors.surfaceElevated,
        ),
      );
  }
}

class _ExportRow extends StatelessWidget {
  const _ExportRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return PressableScale(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.borderHairline),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: colors.accentPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: text.labelLarge?.copyWith(color: colors.inkPrimary),
              ),
            ),
            Icon(Icons.download, size: 18, color: colors.inkSecondary),
          ],
        ),
      ),
    );
  }
}

class _ImportRow extends StatelessWidget {
  const _ImportRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return PressableScale(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.accentTint.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: colors.accentPrimary.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.restore, size: 20, color: colors.accentOnTint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Import Backup (.json)',
                style: text.labelLarge?.copyWith(
                  color: colors.accentOnTint,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.upload_file, size: 18, color: colors.accentOnTint),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------- palette section

class _PaletteSection extends ConsumerWidget {
  const _PaletteSection({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme text = Theme.of(context).textTheme;
    final bool isDark = ref.watch(themeModeProvider) == ThemeMode.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.color_lens, size: 20, color: colors.accentPrimary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Sanctuary Reading Palette',
                style: text.labelLarge?.copyWith(
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Low ocular strain color formulation.',
          style: text.bodySmall?.copyWith(color: colors.inkSecondary),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _PaletteSwatch(
                label: 'Warm Paper',
                active: !isDark,
                swatchColor: colors.bgPrimary,
                inkColor: colors.inkPrimary,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.light),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PaletteSwatch(
                label: 'Warm Charcoal',
                active: isDark,
                swatchColor: colors.surfaceCard,
                inkColor: colors.inkPrimary,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.dark),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({
    required this.label,
    required this.active,
    required this.swatchColor,
    required this.inkColor,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color swatchColor;
  final Color inkColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return PressableScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: active ? colors.surfaceCard : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? colors.accentPrimary : colors.borderHairline,
            width: active ? 2 : 1,
          ),
        ),
        child: Column(
          children: <Widget>[
            Container(
              height: 40,
              decoration: BoxDecoration(
                color: swatchColor,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: colors.borderHairline),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: inkColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: active
                          ? colors.accentPrimary
                          : colors.borderHairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                if (active)
                  Icon(
                    Icons.check_circle,
                    size: 16,
                    color: colors.accentPrimary,
                  ),
                Text(
                  label,
                  style: text.labelSmall?.copyWith(
                    color: active ? colors.accentOnTint : colors.inkSecondary,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ version

class _VersionStamp extends StatelessWidget {
  const _VersionStamp();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Column(
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.check_circle_outline,
              size: 14,
              color: colors.accentPrimary,
            ),
            const SizedBox(width: 4),
            Text(
              'Folio v1.0.0 (Build 1)',
              style: text.labelSmall?.copyWith(
                color: colors.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Zero server dependency. Pure local architecture.',
          style: text.bodySmall?.copyWith(color: colors.inkSecondary),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
