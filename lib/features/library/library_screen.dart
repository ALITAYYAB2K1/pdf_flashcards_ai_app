import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/deck_model.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/folio_ui.dart';
import '../ai_generator/ai_provider.dart';
import '../pdf_import/import_pdf_sheet.dart';
import '../settings/settings_screen.dart';
import '../staging/staging_review_screen.dart';
import '../study/study_screen.dart';
import 'library_controller.dart';

/// Library Home — the app's only entry point.
///
/// Layout follows `screens/library_home_1` (Paper) and
/// `screens/library_home_2` (Archive) with the strict two-colour palette.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final AsyncValue<LibrarySnapshot> async = ref.watch(
      libraryControllerProvider,
    );
    final LibrarySnapshot snapshot =
        async.value ?? const LibrarySnapshot.empty();

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      floatingActionButton: const _ImportFab(),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            const _LibraryHeader(),
            Expanded(
              child: RefreshIndicator(
                color: colors.accentPrimary,
                backgroundColor: colors.surfaceCard,
                onRefresh: () =>
                    ref.read(libraryControllerProvider.notifier).refresh(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    FolioSpacing.screen,
                    16,
                    FolioSpacing.screen,
                    FolioSpacing.listBottom,
                  ),
                  children: <Widget>[
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: FolioSpacing.maxContentWidth,
                        ),
                        child: _LibraryBody(async: async, snapshot: snapshot),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryBody extends ConsumerWidget {
  const _LibraryBody({required this.async, required this.snapshot});

  final AsyncValue<LibrarySnapshot> async;
  final LibrarySnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final bool initialLoad = async.isLoading && async.value == null;

    if (initialLoad) {
      return const _LoadingState();
    }
    if (async.hasError && async.value == null) {
      return _ErrorCard(
        message: async.error?.toString() ?? 'Unknown database error.',
        onRetry: controller.refresh,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SanctuaryRow(),
        const SizedBox(height: 12),
        _TodayFocusCard(snapshot: snapshot),
        const SizedBox(height: 20),
        _DeckSectionHeader(
          deckCount: snapshot.decks.length,
          activeCount: snapshot.activeDecks,
          sort: controller.sort,
          onSort: () => controller.setSort(
            controller.sort == DeckSort.due ? DeckSort.newest : DeckSort.due,
          ),
        ),
        const SizedBox(height: 12),
        if (snapshot.isEmpty)
          const _EmptyState()
        else
          for (final DeckSummary deck in snapshot.decks)
            Padding(
              padding: const EdgeInsets.only(bottom: FolioSpacing.cardGap),
              child: _DeckCard(deck: deck),
            ),
      ],
    );
  }
}

// ------------------------------------------------------------------- header

class _LibraryHeader extends ConsumerWidget {
  const _LibraryHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.bgPrimary,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: FolioSpacing.maxContentWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FolioSpacing.screen,
              vertical: 10,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colors.accentPrimary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Icon(
                    Icons.spa_outlined,
                    size: 18,
                    color: colors.accentOnTint,
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Folio',
                      style: text.headlineMedium?.copyWith(height: 1.05),
                    ),
                    const Eyebrow('Library', letterSpacing: 2),
                  ],
                ),
                const Spacer(),
                const _ThemeToggle(),
                const SizedBox(width: 8),
                FolioIconButton(
                  icon: Icons.tune,
                  size: 34,
                  radius: AppTheme.pillRadius,
                  tooltip: 'Settings',
                  onPressed: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) => const SettingsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Paper ⇄ Archive toggle. Purely tonal: sage tint marks the active side.
class _ThemeToggle extends ConsumerWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final bool isDark = ref.watch(themeModeProvider) == ThemeMode.dark;

    Widget slot({required IconData icon, required bool active}) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: active
              ? (isDark ? colors.accentTint : colors.surfaceCard)
              : Colors.transparent,
          shape: BoxShape.circle,
          border: active
              ? Border.all(color: colors.borderHairline)
              : Border.all(color: Colors.transparent),
        ),
        child: Icon(
          icon,
          size: 15,
          color: active
              ? (isDark ? colors.accentOnTint : colors.accentPrimary)
              : colors.inkSecondary,
        ),
      );
    }

    return Tooltip(
      message: isDark ? 'Switch to Paper mode' : 'Switch to Archive mode',
      child: PressableScale(
        scale: 0.94,
        onTap: () => ref.read(themeModeProvider.notifier).toggle(),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            border: Border.all(color: colors.borderHairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              slot(icon: Icons.light_mode_outlined, active: !isDark),
              slot(icon: Icons.dark_mode_outlined, active: isDark),
            ],
          ),
        ),
      ),
    );
  }
}

class _SanctuaryRow extends StatelessWidget {
  const _SanctuaryRow();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Row(
      children: <Widget>[
        Icon(Icons.spa_outlined, size: 18, color: colors.accentPrimary),
        const SizedBox(width: 6),
        const Eyebrow('Study Sanctuary'),
        const Spacer(),
        Text(
          'Offline · FSRS',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: colors.inkSecondary),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- focus card

class _TodayFocusCard extends ConsumerWidget {
  const _TodayFocusCard({required this.snapshot});

  final LibrarySnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final int due = snapshot.dueToday;
    final int decks = snapshot.decks.length;

    return FolioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Eyebrow('Daily Session'),
                    const SizedBox(height: 2),
                    Text("Today's Focus", style: text.headlineMedium),
                  ],
                ),
              ),
              PillTag(
                label: snapshot.activity.streakDays > 0
                    ? '${snapshot.activity.streakDays}d Streak'
                    : 'Start streak',
                icon: Icons.eco_outlined,
                tone: PillTone.tint,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: '$due ${due == 1 ? 'card' : 'cards'}',
                  style: text.bodyMedium?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: decks == 1
                      ? ' scheduled in 1 chapter deck today.'
                      : ' scheduled across $decks chapter decks today.',
                  style: text.bodyMedium?.copyWith(color: colors.inkSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _WeeklyRhythm(days: snapshot.activity.lastSevenDays),
          const SizedBox(height: 20),
          _PrimaryAction(
            label: 'Start Daily Review',
            icon: Icons.play_arrow_rounded,
            badge: '$due Due',
            enabled: due > 0,
            onTap: () {
              if (due == 0) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Nothing due right now — your queue is clear.',
                      ),
                    ),
                  );
                return;
              }
              _startStudy(context, ref);
            },
          ),
        ],
      ),
    );
  }
}

class _WeeklyRhythm extends StatelessWidget {
  const _WeeklyRhythm({required this.days});

  final List<bool> days;

  static const List<String> _initials = <String>[
    'M',
    'T',
    'W',
    'T',
    'F',
    'S',
    'S',
  ];

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderHairline),
      ),
      child: Row(
        children: <Widget>[
          const Flexible(child: Eyebrow('Weekly Rhythm', letterSpacing: 1)),
          const SizedBox(width: 8),
          for (int i = 0; i < 7; i++)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 7),
              child: Column(
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: days[i]
                          ? colors.accentPrimary
                          : colors.borderHairline,
                      border: i == 6 && !days[i]
                          ? Border.all(
                              color: colors.accentPrimary.withValues(
                                alpha: 0.45,
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _initials[i],
                    style: text.labelSmall?.copyWith(
                      fontSize: 9,
                      height: 1,
                      letterSpacing: 0.4,
                      color: i == 6
                          ? colors.accentPrimary
                          : colors.inkSecondary,
                      fontWeight: i == 6 ? FontWeight.w700 : FontWeight.w600,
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

/// Full-width sage action with an embedded due-count badge.
class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.label,
    required this.icon,
    required this.badge,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String badge;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final Color foreground = enabled ? colors.onAccent : colors.inkSecondary;

    return PressableScale(
      onTap: onTap,
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: enabled ? colors.accentPrimary : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: 6),
            Text(label, style: text.labelLarge?.copyWith(color: foreground)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: enabled ? colors.accentDeep : colors.surfaceCard,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                badge,
                style: text.labelSmall?.copyWith(
                  color: enabled ? colors.onAccent : colors.inkSecondary,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- deck section

class _DeckSectionHeader extends StatelessWidget {
  const _DeckSectionHeader({
    required this.deckCount,
    required this.activeCount,
    required this.sort,
    required this.onSort,
  });

  final int deckCount;
  final int activeCount;
  final DeckSort sort;
  final VoidCallback onSort;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    'Chapter Decks',
                    style: text.headlineSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  deckCount == 0
                      ? 'empty'
                      : (activeCount > 0
                            ? '$activeCount active'
                            : 'all caught up'),
                  style: text.labelSmall?.copyWith(color: colors.inkSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PressableScale(
            scale: 0.96,
            onTap: onSort,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                children: <Widget>[
                  Text(
                    sort == DeckSort.due ? 'Sort by due' : 'Sort by newest',
                    style: text.labelMedium?.copyWith(
                      color: colors.accentPrimary,
                    ),
                  ),
                  Icon(
                    sort == DeckSort.due ? Icons.expand_more : Icons.swap_vert,
                    size: 15,
                    color: colors.accentPrimary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckCard extends ConsumerWidget {
  const _DeckCard({required this.deck});

  final DeckSummary deck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool hasDue = deck.dueCards > 0;

    return FolioCard(
      onTap: () =>
          _startStudy(context, ref, deckId: deck.id, deckTitle: deck.title),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Eyebrow(
                      deck.topicTag ?? 'Chapter deck',
                      letterSpacing: 1.2,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      deck.title,
                      style: text.headlineMedium?.copyWith(height: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FolioIconButton(
                icon: Icons.more_vert,
                tooltip: 'Deck options',
                onPressed: () => _showDeckOptions(context, ref, deck),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Icon(
                Icons.auto_stories_outlined,
                size: 15,
                color: colors.inkSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  deck.sourceLabel,
                  style: text.bodySmall?.copyWith(color: colors.inkSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              PillTag(
                label: '${deck.dueCards} Due',
                tone: hasDue ? PillTone.tint : PillTone.neutral,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${deck.totalCards} cards total',
                  style: text.labelSmall?.copyWith(color: colors.inkSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Spacer(),
              Text(
                '${deck.masteryPercent}% mastered',
                style: text.labelSmall?.copyWith(
                  color: colors.accentPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TonalProgressBar(value: deck.mastery),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Icon(Icons.schedule, size: 14, color: colors.inkSecondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '~${deck.estimatedMinutes} min session',
                  style: text.labelSmall?.copyWith(color: colors.inkSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Spacer(),
              _StudyNowButton(
                onTap: () => _startStudy(
                  context,
                  ref,
                  deckId: deck.id,
                  deckTitle: deck.title,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StudyNowButton extends StatelessWidget {
  const _StudyNowButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return PressableScale(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: colors.accentTint,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          border: Border.all(
            color: colors.accentPrimary.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Study Now',
              style: text.labelMedium?.copyWith(
                color: colors.accentOnTint,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_forward, size: 15, color: colors.accentOnTint),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ empty / states

class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return FolioCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colors.accentTint,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.accentPrimary.withValues(alpha: 0.3),
                ),
              ),
              child: Icon(
                Icons.auto_stories_outlined,
                size: 24,
                color: colors.accentOnTint,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Your library is empty',
            style: text.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'Import a PDF chapter, or load a sample chapter to try the full '
            'FSRS study loop right now.',
            style: text.bodyMedium?.copyWith(color: colors.inkSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: () => ref
                  .read(libraryControllerProvider.notifier)
                  .loadSampleChapter(),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Load Sample Chapter'),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Sample · Chapter 4: Database Normalization · 8 cards',
            style: text.labelSmall?.copyWith(color: colors.inkSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 320,
      child: Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: context.colors.accentPrimary,
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return FolioCard(
      borderColor: colors.accentDeep,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.error_outline, size: 20, color: colors.accentDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Library unavailable', style: text.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: text.bodySmall?.copyWith(color: colors.inkSecondary),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 40,
            child: OutlinedButton(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------- sheets

void _showSettingsSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext _) => const _SettingsSheet(),
  );
}

class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final ThemeMode mode = ref.watch(themeModeProvider);

    return SafeArea(
      top: false,
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: FolioSpacing.maxContentWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Eyebrow('Preferences'),
                const SizedBox(height: 2),
                Text('Settings', style: text.headlineMedium),
                const SizedBox(height: 20),
                const Eyebrow('Appearance'),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ModeTile(
                        label: 'Paper',
                        icon: Icons.light_mode_outlined,
                        selected: mode != ThemeMode.dark,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .set(ThemeMode.light),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ModeTile(
                        label: 'Archive',
                        icon: Icons.dark_mode_outlined,
                        selected: mode == ThemeMode.dark,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .set(ThemeMode.dark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                HairlineDivider(),
                const SizedBox(height: 16),
                const Eyebrow('Study engine'),
                const SizedBox(height: 8),
                _InfoRow(label: 'Spaced repetition', value: 'FSRS · on-device'),
                const SizedBox(height: 8),
                _InfoRow(
                  label: 'Card generation',
                  value: 'Stage 2',
                  muted: true,
                ),
                const SizedBox(height: 20),
                HairlineDivider(),
                const SizedBox(height: 16),
                Text(
                  'Folio keeps every deck, schedule and review log on this '
                  'device. No account, no cloud, no tracking.',
                  style: text.bodySmall?.copyWith(color: colors.inkSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return PressableScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 46,
        decoration: BoxDecoration(
          color: selected ? colors.accentTint : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          border: Border.all(
            color: selected ? colors.accentPrimary : colors.borderHairline,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              icon,
              size: 17,
              color: selected ? colors.accentOnTint : colors.inkSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: text.labelMedium?.copyWith(
                color: selected ? colors.accentOnTint : colors.inkSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.muted = false,
  });

  final String label;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: text.bodyMedium?.copyWith(color: colors.inkPrimary),
          ),
        ),
        PillTag(
          label: value,
          tone: muted ? PillTone.neutral : PillTone.tint,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
      ],
    );
  }
}

void _showDeckOptions(BuildContext context, WidgetRef ref, DeckSummary deck) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final AppColors colors = sheetContext.colors;
      final TextTheme text = Theme.of(sheetContext).textTheme;
      return SafeArea(
        top: false,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FolioSpacing.maxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Eyebrow(deck.topicTag ?? 'Chapter deck'),
                  const SizedBox(height: 2),
                  Text(deck.title, style: text.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    deck.sourceLabel,
                    style: text.bodySmall?.copyWith(color: colors.inkSecondary),
                  ),
                  const SizedBox(height: 16),
                  _SheetAction(
                    icon: Icons.play_arrow_rounded,
                    label: 'Study this deck',
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _startStudy(
                        context,
                        ref,
                        deckId: deck.id,
                        deckTitle: deck.title,
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  _SheetAction(
                    icon: Icons.delete_outline,
                    label: 'Delete deck',
                    danger: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _confirmDelete(context, ref, deck);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final Color border = danger ? colors.accentDeep : colors.borderHairline;

    return PressableScale(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          border: Border.all(color: border, width: danger ? 2 : 1),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color: danger ? colors.accentDeep : colors.inkPrimary,
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: text.labelLarge?.copyWith(
                color: danger ? colors.accentDeep : colors.inkPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  DeckSummary deck,
) async {
  final AppColors colors = context.colors;
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        backgroundColor: colors.surfaceCard,
        title: const Text('Delete this deck?'),
        content: Text(
          '“${deck.title}” and its ${deck.totalCards} cards plus review '
          'history will be removed from this device.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.accentDeep,
              foregroundColor: colors.onAccent,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      );
    },
  );

  if (confirmed != true) {
    return;
  }
  await ref.read(libraryControllerProvider.notifier).deleteDeck(deck.id);
}

// ---------------------------------------------------------------------- FAB

class _ImportFab extends ConsumerWidget {
  const _ImportFab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return FloatingActionButton.extended(
      onPressed: () => _showImportSheet(context, ref),
      backgroundColor: colors.accentPrimary,
      foregroundColor: colors.onAccent,
      elevation: 0,
      highlightElevation: 0,
      shape: StadiumBorder(
        side: BorderSide(color: colors.accentDeep.withValues(alpha: 0.35)),
      ),
      icon: const Icon(Icons.note_add_outlined, size: 20),
      label: Text(
        'Import PDF',
        style: text.labelLarge?.copyWith(color: colors.onAccent),
      ),
    );
  }
}

void _showImportSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final AppColors colors = sheetContext.colors;
      final TextTheme text = Theme.of(sheetContext).textTheme;
      return SafeArea(
        top: false,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FolioSpacing.maxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Eyebrow('New chapter deck'),
                  const SizedBox(height: 2),
                  Text('Import PDF', style: text.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Stage 2 adds on-device PDF parsing and AI card '
                    'generation. Stage 1 already covers the library, FSRS '
                    'scheduling and the study loop.',
                    style: text.bodyMedium?.copyWith(
                      color: colors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SheetAction(
                    icon: Icons.auto_awesome_outlined,
                    label: 'Load Sample Chapter',
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      ref
                          .read(libraryControllerProvider.notifier)
                          .loadSampleChapter();
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('Got it'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ----------------------------------------------------------------- helpers

Future<void> _startStudy(
  BuildContext context,
  WidgetRef ref, {
  int? deckId,
  String? deckTitle,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext _) =>
          StudyScreen(deckId: deckId, deckTitle: deckTitle),
    ),
  );
  if (!context.mounted) {
    return;
  }
  await ref.read(libraryControllerProvider.notifier).refresh();
}
