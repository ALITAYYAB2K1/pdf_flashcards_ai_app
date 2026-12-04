import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' show Rating;
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/flashcard_model.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/cloze_text.dart';
import '../../core/widgets/folio_ui.dart';
import 'fsrs_service.dart';

/// Active study session.
///
/// Mirrors `screens/active_flashcard_study` (Paper) and
/// `screens/active_flashcard_study_dark_mode` (Archive): progress spine,
/// layered index cards, tactile 3D flip, cloze rendering and the four tonal
/// FSRS rating buttons.
class StudyScreen extends ConsumerStatefulWidget {
  const StudyScreen({
    super.key,
    this.deckId,
    this.deckTitle,
    this.cram = false,
  });

  /// Null studies every due card in the library.
  final int? deckId;
  final String? deckTitle;

  /// Reviews every card in the deck without changing FSRS intervals.
  final bool cram;

  @override
  ConsumerState<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends ConsumerState<StudyScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  final FsrsService _fsrs = FsrsService.instance;

  List<FlashcardModel> _queue = const <FlashcardModel>[];
  bool _loading = true;
  Object? _error;
  int _index = 0;
  bool _revealed = false;
  bool _bookmarked = false;
  bool _saving = false;
  Map<Rating, String> _labels = const <Rating, String>{};
  final Map<Rating, int> _ratedCounts = <Rating, int>{
    for (final Rating rating in Rating.values) rating: 0,
  };

  @override
  void initState() {
    super.initState();
    _flip.addListener(_syncReveal);
    _load();
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  void _syncReveal() {
    final bool revealed = _flip.value >= 0.5;
    if (revealed != _revealed) {
      setState(() => _revealed = revealed);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final DatabaseHelper database = DatabaseHelper.instance;
      final int? deckId = widget.deckId;
      final List<FlashcardModel> cards;
      if (widget.cram) {
        cards = deckId == null
            ? await database.loadAllCards()
            : await database.loadDeckCards(deckId);
      } else {
        cards = await database.loadDueCards(deckId: deckId);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _queue = cards;
        _index = 0;
        _revealed = false;
        _bookmarked = false;
        _labels = cards.isEmpty
            ? const <Rating, String>{}
            : _fsrs.previewLabels(cards.first);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _toggleFlip() {
    if (_index >= _queue.length) {
      return;
    }
    if (_flip.value < 0.5) {
      _flip.forward();
    } else {
      _flip.reverse();
    }
  }

  Future<void> _rate(Rating rating) async {
    if (_saving || _index >= _queue.length) {
      return;
    }
    final FlashcardModel card = _queue[_index];
    setState(() => _saving = true);
    try {
      if (!widget.cram) {
        await _fsrs.rate(card, rating);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _ratedCounts[rating] = (_ratedCounts[rating] ?? 0) + 1;
        _index += 1;
        _revealed = false;
        _bookmarked = false;
        _saving = false;
        _labels = _index < _queue.length
            ? _fsrs.previewLabels(_queue[_index])
            : const <Rating, String>{};
      });
      _flip.value = 0;
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Could not save this review: $error')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FolioSpacing.maxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                FolioSpacing.screen,
                6,
                FolioSpacing.screen,
                10,
              ),
              child: _buildBody(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return _StudyScaffold(
        onClose: () => Navigator.of(context).maybePop(),
        child: const Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }

    if (_error != null) {
      return _StudyScaffold(
        onClose: () => Navigator.of(context).maybePop(),
        child: Center(
          child: _StudyError(message: _error.toString(), onRetry: _load),
        ),
      );
    }

    if (_queue.isEmpty) {
      return _StudyScaffold(
        onClose: () => Navigator.of(context).maybePop(),
        child: _NothingDue(
          deckTitle: widget.deckTitle,
          onClose: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    if (_index >= _queue.length) {
      return _StudyScaffold(
        onClose: () => Navigator.of(context).maybePop(),
        child: _SessionComplete(
          counts: _ratedCounts,
          deckTitle: widget.deckTitle,
          onDone: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    final FlashcardModel card = _queue[_index];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SessionTopBar(
          position: _index + 1,
          total: _queue.length,
          bookmarked: _bookmarked,
          onClose: () => Navigator.of(context).maybePop(),
          onBookmark: () => setState(() => _bookmarked = !_bookmarked),
        ),
        const SizedBox(height: 2),
        TonalProgressBar(value: (_index + 1) / _queue.length, height: 4),
        const SizedBox(height: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // Keep the index card at paper proportions instead of letting it
              // stretch to the full viewport height.
              final double target = (constraints.maxHeight * 0.94).clamp(
                300.0,
                600.0,
              );
              final double height = math.min(target, constraints.maxHeight);
              return Center(
                child: SizedBox(
                  height: height,
                  width: double.infinity,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (Widget? current, List<Widget> previous) =>
                        Stack(
                          fit: StackFit.expand,
                          children: <Widget>[...previous, ?current],
                        ),
                    transitionBuilder:
                        (Widget child, Animation<double> animation) {
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0.05, 0),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                    child: _FlipCardStage(
                      key: ValueKey<int>(card.id ?? _index),
                      card: card,
                      deckTitle: widget.deckTitle,
                      animation: _flip,
                      revealed: _revealed,
                      onTap: _toggleFlip,
                      onSwipe: _rate,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _StudyContextRow(deckTitle: widget.deckTitle),
        const SizedBox(height: 8),
        _RatingBar(labels: _labels, enabled: !_saving, onRate: _rate),
      ],
    );
  }
}

/// Shared column shell for loading / empty / error / completion states.
class _StudyScaffold extends StatelessWidget {
  const _StudyScaffold({required this.onClose, required this.child});

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SessionTopBar(
          position: 0,
          total: 0,
          bookmarked: false,
          onClose: onClose,
          onBookmark: null,
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _SessionTopBar extends StatelessWidget {
  const _SessionTopBar({
    required this.position,
    required this.total,
    required this.bookmarked,
    required this.onClose,
    required this.onBookmark,
  });

  final int position;
  final int total;
  final bool bookmarked;
  final VoidCallback onClose;
  final VoidCallback? onBookmark;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Row(
      children: <Widget>[
        IconButton(
          onPressed: onClose,
          tooltip: 'Exit study session',
          icon: const Icon(Icons.close, size: 22),
          color: colors.inkSecondary,
          visualDensity: VisualDensity.compact,
        ),
        Expanded(
          child: Center(
            child: Text(
              total == 0 ? 'SESSION' : 'CARD $position OF $total',
              style: text.labelMedium?.copyWith(
                letterSpacing: 1.4,
                color: colors.inkSecondary,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onBookmark,
          tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark card',
          icon: Icon(
            bookmarked ? Icons.bookmark : Icons.bookmark_border,
            size: 22,
          ),
          color: bookmarked ? colors.accentPrimary : colors.inkSecondary,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}

// ------------------------------------------------------------- flip card

class _FlipCardStage extends StatelessWidget {
  const _FlipCardStage({
    super.key,
    required this.card,
    required this.deckTitle,
    required this.animation,
    required this.revealed,
    required this.onTap,
    required this.onSwipe,
  });

  final FlashcardModel card;
  final String? deckTitle;
  final Animation<double> animation;
  final bool revealed;
  final VoidCallback onTap;
  final ValueChanged<Rating> onSwipe;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onHorizontalDragEnd: (DragEndDetails details) {
        final double velocity = details.primaryVelocity ?? 0;
        if (velocity > 260) {
          onSwipe(Rating.good);
        } else if (velocity < -260) {
          onSwipe(Rating.again);
        }
      },
      child: AnimatedBuilder(
        animation: animation,
        builder: (BuildContext context, Widget? _) {
          final double angle = animation.value * math.pi;
          final bool showBack = animation.value >= 0.5;

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned.fill(
                  child: IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, 11),
                      child: Transform.scale(
                        scale: 0.93,
                        child: _BackingPlate(
                          color: colors.surfaceElevated,
                          borderColor: colors.borderHairline.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, 6),
                      child: Transform.scale(
                        scale: 0.965,
                        child: _BackingPlate(
                          color: colors.surfaceCard,
                          borderColor: colors.borderHairline,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0015)
                      ..rotateY(angle),
                    child: showBack
                        ? Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()..rotateY(math.pi),
                            child: _CardFace(
                              card: card,
                              deckTitle: deckTitle,
                              isBack: true,
                              revealed: revealed,
                            ),
                          )
                        : _CardFace(
                            card: card,
                            deckTitle: deckTitle,
                            isBack: false,
                            revealed: revealed,
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BackingPlate extends StatelessWidget {
  const _BackingPlate({required this.color, required this.borderColor});

  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: borderColor),
      ),
    );
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.card,
    required this.deckTitle,
    required this.isBack,
    required this.revealed,
  });

  final FlashcardModel card;
  final String? deckTitle;
  final bool isBack;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String? tag = card.tag;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: colors.borderHairline),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: tag == null || tag.isEmpty
                      ? const SizedBox.shrink()
                      : PillTag(
                          label: tag,
                          dot: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          style: text.labelSmall,
                        ),
                ),
              ),
              const SizedBox(width: 8),
              PillTag(
                label: card.sourcePage == null
                    ? 'p. —'
                    : 'p. ${card.sourcePage}',
                tone: PillTone.neutral,
                icon: Icons.auto_stories,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                style: text.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const HairlineDivider(),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(constraints.maxHeight - 32, 140),
                    ),
                    child: Center(
                      child: _CardContent(card: card, isBack: isBack),
                    ),
                  ),
                );
              },
            ),
          ),
          const HairlineDivider(),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Transform.rotate(
                angle: isBack ? math.pi : 0,
                child: Icon(Icons.sync, size: 17, color: colors.inkSecondary),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  revealed
                      ? 'Tap card to view prompt'
                      : 'Tap card to reveal answer',
                  style: text.labelSmall?.copyWith(
                    color: colors.inkSecondary,
                    letterSpacing: 0.4,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardContent extends StatelessWidget {
  const _CardContent({required this.card, required this.isBack});

  final FlashcardModel card;
  final bool isBack;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    if (!isBack) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Eyebrow('Question', letterSpacing: 2),
          const SizedBox(height: 10),
          Text(
            clozePrompt(card.front),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              height: 1.45,
              color: colors.inkPrimary,
            ),
          ),
        ],
      );
    }

    final TextStyle base =
        text.bodyLarge?.copyWith(
          fontSize: 16,
          height: 1.45,
          fontWeight: FontWeight.w400,
          color: colors.inkPrimary,
        ) ??
        TextStyle(color: colors.inkPrimary, height: 1.45);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Eyebrow('Answer', color: colors.accentPrimary, letterSpacing: 2),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              for (final ClozePart part in clozeParts(card.back))
                TextSpan(
                  text: part.text,
                  style: part.isAnswer
                      ? base.copyWith(
                          color: colors.accentOnTint,
                          backgroundColor: colors.accentTint,
                          fontWeight: FontWeight.w600,
                        )
                      : base,
                ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ session chrome

class _StudyContextRow extends StatelessWidget {
  const _StudyContextRow({required this.deckTitle});

  final String? deckTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle? label = text.labelSmall?.copyWith(
      color: colors.inkSecondary,
    );

    return Row(
      children: <Widget>[
        Icon(Icons.library_books, size: 16, color: colors.inkSecondary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            deckTitle ?? 'All due cards',
            style: label,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Icon(Icons.schedule, size: 15, color: colors.inkSecondary),
        const SizedBox(width: 4),
        Text('Review queue', style: label),
      ],
    );
  }
}

class _RatingBar extends StatelessWidget {
  const _RatingBar({
    required this.labels,
    required this.enabled,
    required this.onRate,
  });

  final Map<Rating, String> labels;
  final bool enabled;
  final ValueChanged<Rating> onRate;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _RatingButton(
                rating: Rating.again,
                label: 'Again',
                interval: labels[Rating.again] ?? '1m',
                enabled: enabled,
                onTap: onRate,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _RatingButton(
                rating: Rating.hard,
                label: 'Hard',
                interval: labels[Rating.hard] ?? '12h',
                enabled: enabled,
                onTap: onRate,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _RatingButton(
                rating: Rating.good,
                label: 'Good',
                interval: labels[Rating.good] ?? '3d',
                enabled: enabled,
                onTap: onRate,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _RatingButton(
                rating: Rating.easy,
                label: 'Easy',
                interval: labels[Rating.easy] ?? '7d',
                enabled: enabled,
                onTap: onRate,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.swipe, size: 15, color: colors.inkSecondary),
            const SizedBox(width: 6),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: 'Swipe left for ',
                      style: text.labelSmall?.copyWith(
                        color: colors.inkSecondary,
                      ),
                    ),
                    TextSpan(
                      text: 'Again',
                      style: text.labelSmall?.copyWith(
                        color: colors.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: ', right for ',
                      style: text.labelSmall?.copyWith(
                        color: colors.inkSecondary,
                      ),
                    ),
                    TextSpan(
                      text: 'Good',
                      style: text.labelSmall?.copyWith(
                        color: colors.accentPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RatingButton extends StatelessWidget {
  const _RatingButton({
    required this.rating,
    required this.label,
    required this.interval,
    required this.enabled,
    required this.onTap,
  });

  final Rating rating;
  final String label;
  final String interval;
  final bool enabled;
  final ValueChanged<Rating> onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    // UI.md tonal ladder — never rainbow colours.
    final (
      Color background,
      Color border,
      Color ink,
      Color intervalInk,
    ) = switch (rating) {
      Rating.again => (
        colors.surfaceElevated,
        colors.borderHairline,
        colors.inkPrimary,
        colors.inkSecondary,
      ),
      Rating.hard => (
        colors.surfaceCard,
        colors.accentPrimary,
        colors.inkPrimary,
        colors.inkSecondary,
      ),
      Rating.good => (
        colors.accentTint,
        colors.accentPrimary,
        colors.accentOnTint,
        colors.accentOnTint.withValues(alpha: 0.85),
      ),
      Rating.easy => (
        colors.accentPrimary,
        colors.accentPrimary,
        colors.onAccent,
        colors.onAccent.withValues(alpha: 0.85),
      ),
    };

    return PressableScale(
      scale: 0.95,
      onTap: enabled ? () => onTap(rating) : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: text.labelMedium?.copyWith(
                  color: ink,
                  fontWeight: rating == Rating.good || rating == Rating.easy
                      ? FontWeight.w700
                      : FontWeight.w600,
                ),
                maxLines: 1,
              ),
              const SizedBox(height: 2),
              Text(
                interval,
                style: text.labelSmall?.copyWith(
                  color: intervalInk,
                  letterSpacing: 0.3,
                ),
                maxLines: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------- terminal states

class _NothingDue extends StatelessWidget {
  const _NothingDue({required this.deckTitle, required this.onClose});

  final String? deckTitle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Center(
      child: FolioCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                  Icons.check_circle_outline,
                  size: 26,
                  color: colors.accentOnTint,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing due right now',
              style: text.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              deckTitle == null
                  ? 'Every card in your library is scheduled for a future '
                        'review. Come back when the next one is due.'
                  : '“$deckTitle” is fully scheduled. The next card will '
                        'surface on its FSRS due date.',
              style: text.bodyMedium?.copyWith(color: colors.inkSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: onClose,
                child: const Text('Back to Library'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionComplete extends StatelessWidget {
  const _SessionComplete({
    required this.counts,
    required this.deckTitle,
    required this.onDone,
  });

  final Map<Rating, int> counts;
  final String? deckTitle;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final int reviewed = counts.values.fold(0, (int sum, int n) => sum + n);

    Widget row(Rating rating, String label) {
      final int count = counts[rating] ?? 0;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: <Widget>[
            Text(
              label,
              style: text.bodySmall?.copyWith(color: colors.inkSecondary),
            ),
            const Spacer(),
            PillTag(
              label: '$count',
              tone: rating == Rating.easy || rating == Rating.good
                  ? PillTone.tint
                  : PillTone.neutral,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            ),
          ],
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        child: FolioCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: colors.accentPrimary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Icon(
                    Icons.auto_stories,
                    size: 26,
                    color: colors.accentOnTint,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Session complete',
                style: text.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                reviewed == 1
                    ? '1 card scheduled${deckTitle == null ? '' : ' in $deckTitle'}.'
                    : '$reviewed cards scheduled${deckTitle == null ? '' : ' in $deckTitle'}.',
                style: text.bodyMedium?.copyWith(color: colors.inkSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              const HairlineDivider(),
              const SizedBox(height: 14),
              row(Rating.again, 'Again'),
              row(Rating.hard, 'Hard'),
              row(Rating.good, 'Good'),
              row(Rating.easy, 'Easy'),
              const SizedBox(height: 14),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: onDone,
                  child: const Text('Back to Library'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudyError extends StatelessWidget {
  const _StudyError({required this.message, required this.onRetry});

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
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.error_outline, size: 20, color: colors.accentDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Could not open the session',
                  style: text.titleMedium,
                ),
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
