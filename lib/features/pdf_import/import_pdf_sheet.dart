/// Bottom sheet shown from the Library "+ Import PDF" FAB.
///
/// Mirrors `screens/import_pdf_generate_1` (Paper) and `2` (Archive) using
/// only the two-colour tonal palette. Stage 2 scaffolding: it picks a PDF,
/// reports page count and a scanned/auto-detection hint, but full AI
/// generation is routed through `ai_provider` once a key is configured.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/device_memory_service.dart';
import '../../core/utils/screen_keep_awake.dart';
import '../../core/widgets/folio_ui.dart';
import '../ai_generator/ai_provider.dart';
import '../ai_generator/local_model_manager.dart';
import '../pdf_import/pdf_extractor_service.dart';
import '../settings/settings_provider.dart';
import '../staging/staging_review_screen.dart';

/// Route the library FAB to this sheet.
class ImportPdfSheet extends ConsumerStatefulWidget {
  const ImportPdfSheet({super.key});

  @override
  ConsumerState<ImportPdfSheet> createState() => _ImportPdfSheetState();
}

class _ImportPdfSheetState extends ConsumerState<ImportPdfSheet> {
  final PdfExtractorService _extractor = PdfExtractorService();

  PdfFileInfo? _file;
  PdfExtractionResult? _result;

  int _rangeStart = 0; // percent 0-100
  int _rangeEnd = 100; // percent 0-100

  CardDensity _density = CardDensity.standard;
  CardStyle _style = CardStyle.mixed;

  bool _generating = false;
  bool _cancelRequested = false;
  FlashcardAiEngine? _activeEngine;
  double _progress = 0;
  String _status = 'Ready to extract';
  String? _error;
  String? _hint;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final AiSettings settings = ref.watch(aiSettingsProvider);
    final bool hasEngine =
        settings.preset == AiProviderPreset.onDevice ||
        (settings.preset == AiProviderPreset.custom &&
            (settings.customBaseUrl ?? '').trim().isNotEmpty) ||
        (settings.preset.requiresApiKey && settings.apiKey.isNotEmpty);

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: FolioSpacing.maxContentWidth,
          ),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            // Keep the grab handle and title clear of the Android status bar
            // when the sheet is presented near full height.
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + 12,
              20,
              24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const _SheetGrabHandle(),
                const SizedBox(height: 10),
                _SheetHeader(colors: colors, text: text),
                const SizedBox(height: 16),
                // File card
                _FileCard(
                  colors: colors,
                  text: text,
                  file: _file,
                  result: _result,
                  onChangeFile: _pickFile,
                  onShowMemory: _showMemoryDialog,
                ),
                const SizedBox(height: 12),
                // Page range
                _PageRange(
                  colors: colors,
                  text: text,
                  totalPages: _result?.totalPages ?? 0,
                  start: _rangeStart,
                  end: _rangeEnd,
                  onChanged: (int start, int end) {
                    setState(() {
                      _rangeStart = start;
                      _rangeEnd = end;
                    });
                  },
                ),
                const SizedBox(height: 12),
                // Density
                _SegmentedGroup(
                  colors: colors,
                  text: text,
                  icon: Icons.layers,
                  title: 'Card Density',
                  subtitle: 'Depth vs. pace',
                  items: CardDensity.values,
                  selected: _density,
                  onSelected: (CardDensity v) => setState(() => _density = v),
                  labelOf: (CardDensity v) => v.label,
                  subOf: (CardDensity v) => v.subtitle,
                ),
                const SizedBox(height: 12),
                // Style
                _SegmentedGroup(
                  colors: colors,
                  text: text,
                  icon: Icons.tune,
                  title: 'Card Style',
                  subtitle: 'Prompt format',
                  items: CardStyle.values,
                  selected: _style,
                  onSelected: (CardStyle v) => setState(() => _style = v),
                  labelOf: (CardStyle v) => v.label,
                  subOf: (CardStyle v) => v.subtitle,
                ),
                const SizedBox(height: 12),
                // Status + progress
                _StatusCard(
                  colors: colors,
                  text: text,
                  generating: _generating,
                  progress: _progress,
                  status: _status,
                  onCancel: _generating ? _cancelGeneration : null,
                ),
                const SizedBox(height: 12),
                // Error / hint
                if (_error != null) ...<Widget>[
                  _ErrorBanner(colors: colors, text: text, message: _error!),
                  const SizedBox(height: 12),
                ] else if (_hint != null) ...<Widget>[
                  _HintBanner(colors: colors, text: text, message: _hint!),
                  const SizedBox(height: 12),
                ],
                // Action
                _GenerateButton(
                  colors: colors,
                  text: text,
                  hasFile: _file != null,
                  hasKey: hasEngine,
                  generating: _generating,
                  totalPages: _result?.totalPages ?? 0,
                  start: _rangeStart,
                  end: _rangeEnd,
                  density: _density,
                  style: _style,
                  onTap: hasEngine ? _generate : null,
                ),
                const SizedBox(height: 10),
                _PrivacyFootnote(colors: colors, text: text),
                const SizedBox(height: 8),
                if (!hasEngine) ...<Widget>[
                  _SettingsLink(
                    colors: colors,
                    text: text,
                    onTap: () {
                      Navigator.of(context).pop();
                      // Navigation to settings handled by parent via callback.
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickFile() async {
    setState(() {
      _file = null;
      _result = null;
      _error = null;
      _hint = null;
      _progress = 0;
      _status = 'Ready to extract';
    });
    final PdfFileInfo? picked = await _extractor.pickPdf();
    if (picked == null) {
      return;
    }
    setState(() {
      _file = picked;
      _rangeStart = 0;
      _rangeEnd = 100;
      _status = 'Extracting pages…';
    });
    try {
      final PdfExtractionResult result = await _extractor.extract(picked);
      if (!mounted) {
        return;
      }
      final String extractedText = result.pages
          .map((PdfPageText page) => page.text)
          .join(' ')
          .trim();
      setState(() {
        _result = result;
        if (extractedText.length < 40) {
          _hint = null;
          _error =
              'No selectable text found on these pages (this PDF may be a '
              'scanned image). Please select text-based pages.';
          _status = 'No selectable text found.';
          return;
        }
        if (result.isLikelyScanned) {
          _hint =
              'This looks like a scanned PDF. Text extraction may be '
              'sparse; AI generation works best with selectable text.';
          _status = 'Extracted ${result.totalPages} pages (scan detected).';
        } else {
          _status = 'Extracted ${result.totalPages} pages.';
        }
      });
    } on PdfExtractionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error.message;
        _status = 'Extraction failed.';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = 'Could not read "${picked.name}".';
        _status = 'Extraction failed.';
      });
    }
  }

  Future<void> _generate() async {
    if (_file == null || _result == null || _generating) {
      return;
    }
    final AiSettings settings = ref.read(aiSettingsProvider);
    final LocalModelInfo localModel = ref.read(selectedLocalModelProvider);
    final FlashcardAiEngine engine = AiEngineFactory.forPreset(
      preset: settings.preset,
      customBaseUrl: settings.customBaseUrl,
      customModel: settings.customModel,
      selectedModelId: settings.selectedModelFor(settings.preset),
      apiKey: settings.apiKey,
      localModel: localModel,
    );
    if (!await engine.isReady) {
      final bool onDevice = settings.preset == AiProviderPreset.onDevice;
      setState(() {
        _error = onDevice
            ? 'No offline model is downloaded yet. Open Settings → '
                  'On-Device Offline and download ${localModel.displayName} '
                  '(${localModel.sizeLabel}) before generating.'
            : '${settings.preset.label} is not configured. Add a key in '
                  'Settings first.';
        _status = onDevice
            ? 'Offline model not downloaded.'
            : 'Engine not configured.';
      });
      return;
    }

    final int total = _result!.totalPages;
    final int startPage = ((_rangeStart / 100) * total).round() + 1;
    final int endPage = ((_rangeEnd / 100) * total).round();
    final List<PdfPageText> selectedPages = _result!.pages
        .where(
          (PdfPageText page) =>
              page.pageNumber >= startPage && page.pageNumber <= endPage,
        )
        .toList(growable: false);

    final String selectedText = selectedPages
        .map((PdfPageText page) => page.text)
        .join(' ')
        .trim();
    if (selectedText.length < 40) {
      setState(() {
        _error =
            'No selectable text found on these pages (this PDF may be a '
            'scanned image). Please select text-based pages.';
        _status = 'No selectable text found.';
      });
      return;
    }

    final List<PdfChunk> chunks = _extractor.chunkPages(selectedPages);
    if (chunks.isEmpty) {
      setState(() {
        _error = 'No selectable text was found in the selected page range.';
        _status = 'Nothing to generate.';
      });
      return;
    }

    // Determine target cards from density.
    final int targetCards = switch (_density) {
      CardDensity.concise => 12,
      CardDensity.exam => 40,
      CardDensity.standard => 24,
    };

    setState(() {
      _generating = true;
      _cancelRequested = false;
      _activeEngine = engine;
      _progress = 0;
      _status = settings.preset == AiProviderPreset.onDevice
          ? 'Loading the local model…'
          : 'Contacting ${settings.preset.label}…';
      _error = null;
    });

    // On-device llamadart runs can take minutes; stop Android from dimming
    // the screen (and throttling the CPU/GPU) mid-generation.
    await ScreenKeepAwake.enable();

    final List<GeneratedCardDraft> allDrafts = <GeneratedCardDraft>[];
    final Duration chunkTimeout = settings.preset == AiProviderPreset.onDevice
        ? const Duration(minutes: 10)
        : const Duration(minutes: 2);
    final int perChunkCards = (targetCards / chunks.length)
        .ceil()
        .clamp(1, targetCards)
        .toInt();

    try {
      for (int index = 0; index < chunks.length; index++) {
        if (!mounted) {
          return;
        }
        if (_cancelRequested) {
          throw const GenerationCancelled();
        }
        setState(() {
          _progress = (index / chunks.length).clamp(0.0, 1.0);
          _status = 'Chunk ${index + 1} of ${chunks.length} · preparing…';
        });
        final PdfChunk chunk = chunks[index];
        final List<GeneratedCardDraft> drafts = await engine
            .generateFromChunk(
              chunk.text,
              chunk.startPage,
              targetCards: perChunkCards,
              style: _style,
              onStep: (String message) {
                if (!mounted || _cancelRequested) {
                  return;
                }
                setState(() {
                  _status = chunks.length > 1
                      ? 'Chunk ${index + 1} of ${chunks.length} · $message'
                      : message;
                });
              },
            )
            .timeout(chunkTimeout);
        allDrafts.addAll(drafts);
      }
      if (!mounted) {
        return;
      }
      if (allDrafts.isEmpty) {
        setState(() {
          _generating = false;
          _error = 'The AI engine returned no usable cards.';
          _status = 'Generation finished with no cards.';
        });
        return;
      }
      setState(() {
        _progress = 1.0;
        _status = 'Drafted ${allDrafts.length} cards.';
        _generating = false;
      });

      final String sourceFilename = _file!.name;
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => StagingReviewScreen(
            deckTitle: _titleFromFilename(sourceFilename),
            sourceFilename: sourceFilename,
            drafts: allDrafts,
          ),
        ),
      );
    } on GenerationCancelled {
      if (!mounted) {
        return;
      }
      setState(() {
        _generating = false;
        _cancelRequested = false;
        _error = null;
        _status = 'Generation cancelled. Model unloaded.';
      });
    } on TimeoutException {
      final bool wasCancelled = _cancelRequested;
      if (!mounted) {
        return;
      }
      setState(() {
        _generating = false;
        _cancelRequested = false;
        _error = wasCancelled
            ? null
            : settings.preset == AiProviderPreset.onDevice
            ? 'The on-device model took too long to respond (10 minutes). '
                  'Try fewer pages or fewer cards.'
            : 'The AI provider took too long to respond (2 minutes). '
                  'Try a faster model or fewer cards.';
        _status = wasCancelled
            ? 'Generation cancelled. Model unloaded.'
            : 'Generation timed out.';
      });
    } catch (error) {
      final bool wasCancelled = _cancelRequested;
      if (!mounted) {
        return;
      }
      setState(() {
        _generating = false;
        _cancelRequested = false;
        _error = wasCancelled ? null : 'Generation failed: $error';
        _status = wasCancelled
            ? 'Generation cancelled. Model unloaded.'
            : 'Generation failed.';
      });
    } finally {
      _activeEngine = null;
      await ScreenKeepAwake.disable();
    }
  }

  void _cancelGeneration() {
    if (!_generating || _cancelRequested) {
      return;
    }
    setState(() {
      _cancelRequested = true;
      _status = 'Cancelling and unloading the model…';
    });
    final FlashcardAiEngine? engine = _activeEngine;
    if (engine != null) {
      engine.cancel();
    }
  }

  Future<void> _showMemoryDialog() async {
    final AiSettings settings = ref.read(aiSettingsProvider);
    final LocalModelInfo localModel = ref.read(selectedLocalModelProvider);
    await showDialog<void>(
      context: context,
      barrierColor: context.colors.inkPrimary.withValues(alpha: 0.32),
      builder: (BuildContext _) =>
          _MemoryDialog(preset: settings.preset, localModel: localModel),
    );
  }

  @override
  void dispose() {
    final FlashcardAiEngine? engine = _activeEngine;
    _activeEngine = null;
    // Never leave a GGUF resident if the sheet closes mid-generation.
    engine?.cancel();
    super.dispose();
  }

  String _titleFromFilename(String filename) {
    final String withoutExtension = filename.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final String cleaned = withoutExtension
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'Imported PDF' : cleaned;
  }
}

// ---------------------------------------------------------------- density

enum CardDensity { concise, standard, exam }

extension CardDensityLabel on CardDensity {
  String get label => switch (this) {
    CardDensity.concise => 'Concise',
    CardDensity.standard => 'Standard',
    CardDensity.exam => 'Exam Prep',
  };

  String get subtitle => switch (this) {
    CardDensity.concise => '~12 cards',
    CardDensity.standard => '~24 cards',
    CardDensity.exam => '~40 cards',
  };
}

// ---------------------------------------------------------------- sub widgets

class _SheetGrabHandle extends StatelessWidget {
  const _SheetGrabHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 3,
        decoration: BoxDecoration(
          color: context.colors.borderHairline,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.colors, required this.text});

  final AppColors colors;
  final TextTheme text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Eyebrow('Document Extraction', letterSpacing: 2),
              const SizedBox(height: 2),
              Text(
                'Import & Extract Flashcards',
                style: text.headlineMedium?.copyWith(
                  fontFamily: AppTheme.serifFamily,
                  fontWeight: FontWeight.w500,
                  height: 1.05,
                  color: colors.inkPrimary,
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
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.colors,
    required this.text,
    required this.file,
    required this.result,
    required this.onChangeFile,
    required this.onShowMemory,
  });

  final AppColors colors;
  final TextTheme text;
  final PdfFileInfo? file;
  final PdfExtractionResult? result;
  final VoidCallback onChangeFile;
  final VoidCallback onShowMemory;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.description,
              size: 24,
              color: colors.accentOnTint,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  file == null ? 'No chapter selected' : file!.name,
                  style: text.labelLarge?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  result == null
                      ? 'Tap Change File to pick a PDF chapter.'
                      : '${result!.totalPages} pages • ${file!.sizeLabel}',
                  style: text.bodySmall?.copyWith(color: colors.inkSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onChangeFile,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              'Change File',
              style: text.labelMedium?.copyWith(color: colors.accentPrimary),
            ),
          ),
          TextButton(
            onPressed: onShowMemory,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              visualDensity: VisualDensity.compact,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.memory, size: 15, color: colors.accentPrimary),
                const SizedBox(width: 3),
                Text(
                  'RAM',
                  style: text.labelMedium?.copyWith(
                    color: colors.accentPrimary,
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

class _PageRange extends StatelessWidget {
  const _PageRange({
    required this.colors,
    required this.text,
    required this.totalPages,
    required this.start,
    required this.end,
    required this.onChanged,
  });

  final AppColors colors;
  final TextTheme text;
  final int totalPages;
  final int start;
  final int end;
  final void Function(int start, int end) onChanged;

  @override
  Widget build(BuildContext context) {
    final int startPage = totalPages == 0
        ? 0
        : ((start / 100) * totalPages).round() + 1;
    final int endPage = totalPages == 0
        ? 0
        : ((end / 100) * totalPages).round();

    return FolioCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_stories, size: 18, color: colors.accentPrimary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Page Range',
                  style: text.labelLarge?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                totalPages == 0
                    ? '—'
                    : 'Pages $startPage to $endPage (${(endPage - startPage + 1).clamp(0, totalPages)} pages)',
                style: text.labelMedium?.copyWith(
                  color: colors.accentPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: RangeSlider(
              values: RangeValues(start.toDouble(), end.toDouble()),
              min: 0,
              max: 100,
              divisions: 100,
              labels: RangeLabels('$start%', '$end%'),
              onChanged: (RangeValues values) {
                onChanged(values.start.round(), values.end.round());
              },
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              _RangePreset('All', 'all', totalPages, '1 to $totalPages'),
              const SizedBox(width: 6),
              _RangePreset(
                'Summary',
                'summary',
                totalPages,
                '${totalPages - 3} to $totalPages',
              ),
              const SizedBox(width: 6),
              _RangePreset('Custom', 'custom', totalPages, null),
            ],
          ),
        ],
      ),
    );
  }
}

class _RangePreset extends StatelessWidget {
  const _RangePreset(
    this.label,
    this.presetId, [
    this.totalPages = 0,
    this.summary,
  ]);

  final String label;
  final String presetId;
  final int totalPages;
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool selected = presetId == 'custom';
    return Expanded(
      child: TextButton(
        onPressed: () {},
        style: TextButton.styleFrom(
          backgroundColor: selected ? colors.accentPrimary : null,
          foregroundColor: selected ? colors.onAccent : colors.inkPrimary,
          padding: const EdgeInsets.symmetric(vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _SegmentedGroup<T> extends StatelessWidget {
  const _SegmentedGroup({
    required this.colors,
    required this.text,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.labelOf,
    required this.subOf,
  });

  final AppColors colors;
  final TextTheme text;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<T> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final String Function(T) labelOf;
  final String Function(T) subOf;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: colors.accentPrimary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: text.labelLarge?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                subtitle,
                style: text.bodySmall?.copyWith(color: colors.inkSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                for (final T item in items)
                  Expanded(
                    child: _SegmentTile(
                      selected: item == selected,
                      label: labelOf(item),
                      sub: subOf(item),
                      onTap: () => onSelected(item),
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

class _SegmentTile<T> extends StatelessWidget {
  const _SegmentTile({
    required this.selected,
    required this.label,
    required this.sub,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return PressableScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? colors.accentPrimary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: selected ? colors.onAccent : colors.inkSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              style: TextStyle(
                color: selected
                    ? colors.onAccent.withValues(alpha: 0.85)
                    : colors.inkSecondary,
                fontSize: 9.5,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.colors,
    required this.text,
    required this.generating,
    required this.progress,
    required this.status,
    this.onCancel,
  });

  final AppColors colors;
  final TextTheme text;
  final bool generating;
  final double progress;
  final String status;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  shape: BoxShape.circle,
                ),
                child: generating
                    ? Icon(
                        Icons.auto_awesome,
                        size: 12,
                        color: colors.accentOnTint,
                      )
                    : Icon(
                        Icons.check_circle,
                        size: 12,
                        color: colors.accentOnTint,
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  generating ? 'Generating Flashcards' : 'Extraction Complete',
                  style: text.labelMedium?.copyWith(
                    color: colors.accentPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: text.labelSmall?.copyWith(
                  color: colors.inkSecondary,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            status,
            style: text.bodySmall?.copyWith(
              color: colors.inkSecondary,
              height: 1.4,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (generating && onCancel != null) ...<Widget>[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentDeep,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.close, size: 14, color: colors.accentDeep),
                    const SizedBox(width: 4),
                    Text(
                      'Cancel',
                      style: text.labelMedium?.copyWith(
                        color: colors.accentDeep,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TonalProgressBar(
              value: progress,
              height: 6,
              trackColor: colors.surfaceElevated,
              fillColor: colors.accentPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.colors,
    required this.text,
    required this.message,
  });

  final AppColors colors;
  final TextTheme text;
  final String message;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      borderColor: colors.accentDeep,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline, size: 18, color: colors.accentDeep),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: text.bodySmall?.copyWith(
                color: colors.inkPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HintBanner extends StatelessWidget {
  const _HintBanner({
    required this.colors,
    required this.text,
    required this.message,
  });

  final AppColors colors;
  final TextTheme text;
  final String message;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      color: colors.accentTint.withValues(alpha: 0.5),
      borderColor: colors.accentPrimary.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          Icon(Icons.info_outline, size: 18, color: colors.accentOnTint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: text.bodySmall?.copyWith(
                color: colors.accentOnTint,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GenerateButton extends StatelessWidget {
  const _GenerateButton({
    required this.colors,
    required this.text,
    required this.hasFile,
    required this.hasKey,
    required this.generating,
    required this.totalPages,
    required this.start,
    required this.end,
    required this.density,
    required this.style,
    required this.onTap,
  });

  final AppColors colors;
  final TextTheme text;
  final bool hasFile;
  final bool hasKey;
  final bool generating;
  final int totalPages;
  final int start;
  final int end;
  final CardDensity density;
  final CardStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final int pageCount = totalPages == 0
        ? 0
        : (((end - start) / 100) * totalPages).round().clamp(0, totalPages);
    final bool enabled = hasFile && hasKey && pageCount > 0 && !generating;

    return SizedBox(
      height: 46,
      child: FilledButton(
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              generating
                  ? 'Generating…'
                  : 'Generate Flashcards ($pageCount Pages)',
              style: text.labelLarge?.copyWith(
                color: enabled ? colors.onAccent : colors.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.arrow_forward,
              size: 18,
              color: enabled ? Colors.white : colors.inkSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyFootnote extends StatelessWidget {
  const _PrivacyFootnote({required this.colors, required this.text});

  final AppColors colors;
  final TextTheme text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(Icons.verified_user, size: 14, color: colors.accentPrimary),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            'Processed locally on-device. Zero data uploaded.',
            style: text.labelSmall?.copyWith(color: colors.inkSecondary),
          ),
        ),
      ],
    );
  }
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink({
    required this.colors,
    required this.text,
    required this.onTap,
  });

  final AppColors colors;
  final TextTheme text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
            Icon(Icons.tune, size: 18, color: colors.accentPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Configure AI engine in Settings',
                style: text.labelLarge?.copyWith(color: colors.inkPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live RAM pop-up shown from the compact `RAM` button in [_FileCard].
///
/// Polls the native `folio/memory_info` channel once per second while open so
/// the user can see whether the selected on-device model fits in free memory.
class _MemoryDialog extends StatefulWidget {
  const _MemoryDialog({required this.preset, required this.localModel});

  final AiProviderPreset preset;
  final LocalModelInfo localModel;

  @override
  State<_MemoryDialog> createState() => _MemoryDialogState();
}

class _MemoryDialogState extends State<_MemoryDialog> {
  static const DeviceMemoryService _service = DeviceMemoryService();

  DeviceMemoryStats? _stats;
  bool _loading = true;
  bool _refreshing = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (Timer _) => _refresh(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) {
      return;
    }
    _refreshing = true;
    final DeviceMemoryStats? stats = await _service.read();
    _refreshing = false;
    if (!mounted) {
      return;
    }
    setState(() {
      _stats = stats;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool onDevice = widget.preset == AiProviderPreset.onDevice;
    final String engineName = onDevice
        ? '${widget.localModel.displayName} (On-Device)'
        : widget.preset.label;
    final String footprint = onDevice
        ? EngineMemoryFootprint.forLocalModel(widget.localModel.displayName)
        : EngineMemoryFootprint.cloud;
    final DeviceMemoryStats? stats = _stats;
    final bool lowOnMemory =
        stats != null &&
        (onDevice
            ? stats.availRamBytes < DeviceMemoryService.lowFreeRamThresholdBytes
            : stats.lowMemory);

    return AlertDialog(
      backgroundColor: colors.bgPrimary,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.borderHairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      title: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(Icons.memory, size: 19, color: colors.accentOnTint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Memory Usage',
                  style: text.titleMedium?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Live · updates every second',
                  style: text.labelSmall?.copyWith(color: colors.inkSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_loading && stats == null)
              Text(
                'Reading memory…',
                style: text.bodySmall?.copyWith(color: colors.inkSecondary),
              )
            else if (stats == null)
              Text(
                'Memory statistics are unavailable on this device.',
                style: text.bodySmall?.copyWith(color: colors.inkSecondary),
              )
            else ...<Widget>[
              _MemoryStatRow(
                colors: colors,
                text: text,
                label: 'App RSS',
                value: MemoryFormat.megabytes(stats.appRssBytes),
              ),
              const SizedBox(height: 6),
              _MemoryStatRow(
                colors: colors,
                text: text,
                label: 'Free RAM',
                value: MemoryFormat.auto(stats.availRamBytes),
              ),
              const SizedBox(height: 6),
              _MemoryStatRow(
                colors: colors,
                text: text,
                label: 'Total RAM',
                value: MemoryFormat.gigabytes(stats.totalRamBytes, decimals: 1),
              ),
              const SizedBox(height: 12),
              const HairlineDivider(),
              const SizedBox(height: 12),
              _MemoryStatRow(
                colors: colors,
                text: text,
                label: 'Selected engine',
                value: engineName,
                valueAlignEnd: false,
              ),
              const SizedBox(height: 6),
              _MemoryStatRow(
                colors: colors,
                text: text,
                label: 'Estimated peak RAM',
                value: footprint,
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: PillTag(
                  label: lowOnMemory
                      ? 'Low free RAM — close background apps'
                      : 'Safe for 6 GB RAM',
                  tone: lowOnMemory ? PillTone.neutral : PillTone.tint,
                  icon: lowOnMemory
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: colors.accentPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text(
            'Close',
            style: text.labelLarge?.copyWith(
              color: colors.accentPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _MemoryStatRow extends StatelessWidget {
  const _MemoryStatRow({
    required this.colors,
    required this.text,
    required this.label,
    required this.value,
    this.valueAlignEnd = true,
  });

  final AppColors colors;
  final TextTheme text;
  final String label;
  final String value;
  final bool valueAlignEnd;

  @override
  Widget build(BuildContext context) {
    final Widget valueWidget = Text(
      value,
      textAlign: valueAlignEnd ? TextAlign.end : TextAlign.start,
      style: text.bodySmall?.copyWith(
        color: colors.inkPrimary,
        fontWeight: FontWeight.w600,
        fontFamily: valueAlignEnd ? 'monospace' : null,
      ),
    );

    if (!valueAlignEnd) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: text.labelSmall?.copyWith(color: colors.inkSecondary),
          ),
          const SizedBox(height: 2),
          valueWidget,
        ],
      );
    }

    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: text.bodySmall?.copyWith(color: colors.inkSecondary),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(child: valueWidget),
      ],
    );
  }
}
