/// Pre-save staged review screen.
///
/// Mirrors `screens/pre_save_staging_review_1` (Paper) and `2` (Archive):
/// generated draft cards are shown before persisting so the user can edit
/// front/back inline, delete weak cards, add a custom card, then tap
/// "Save Deck" to insert into `decks` + `cards` with initial FSRS states.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/deck_model.dart';
import '../../core/models/flashcard_model.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/folio_ui.dart';
import '../ai_generator/ai_provider.dart';
import '../library/library_controller.dart';

/// Holds one editable staged card before it is committed to SQLite.
class StagedCard {
  StagedCard({
    required this.id,
    required this.front,
    required this.back,
    this.tag,
    this.sourcePage,
  });

  final String id;
  String front;
  String back;
  final String? tag;
  final int? sourcePage;

  StagedCard copyWith({String? front, String? back, String? tag}) {
    return StagedCard(
      id: id,
      front: front ?? this.front,
      back: back ?? this.back,
      tag: tag ?? this.tag,
      sourcePage: sourcePage,
    );
  }

  GeneratedCardDraft toDraft() => GeneratedCardDraft(
        front: front,
        back: back,
        tag: tag,
        sourcePage: sourcePage,
      );
}

/// Entry point: opened from the import flow with a list of AI drafts.
class StagingReviewScreen extends ConsumerStatefulWidget {
  const StagingReviewScreen({
    super.key,
    required this.deckTitle,
    required this.sourceFilename,
    required this.drafts,
  });

  final String deckTitle;
  final String sourceFilename;
  final List<GeneratedCardDraft> drafts;

  @override
  ConsumerState<StagingReviewScreen> createState() => _StagingReviewScreenState();
}

class _StagingReviewScreenState extends ConsumerState<StagingReviewScreen> {
  late final List<StagedCard> _cards;
  final Map<String, TextEditingController> _frontControllers = {};
  final Map<String, TextEditingController> _backControllers = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cards = <StagedCard>[];
    for (int i = 0; i < widget.drafts.length; i++) {
      final GeneratedCardDraft draft = widget.drafts[i];
      final StagedCard card = StagedCard(
        id: 'card-${i + 1}',
        front: draft.front,
        back: draft.back,
        tag: draft.tag,
        sourcePage: draft.sourcePage,
      );
      _cards.add(card);
      _frontControllers[card.id] = TextEditingController(text: card.front);
      _backControllers[card.id] = TextEditingController(text: card.back);
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in _frontControllers.values) {
      c.dispose();
    }
    for (final TextEditingController c in _backControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _addCustomCard() {
    final StagedCard card = StagedCard(
      id: 'card-${DateTime.now().millisecondsSinceEpoch}',
      front: '',
      back: '',
      tag: null,
      sourcePage: null,
    );
    setState(() {
      _cards.add(card);
      _frontControllers[card.id] = TextEditingController();
      _backControllers[card.id] = TextEditingController();
    });
  }

  void _discardCard(String id) {
    setState(() {
      _cards.removeWhere((StagedCard c) => c.id == id);
      _frontControllers.remove(id)?.dispose();
      _backControllers.remove(id)?.dispose();
    });
  }

  Future<void> _saveDeck() async {
    if (_saving) {
      return;
    }
    // Persist edits from controllers into the cards.
    for (final StagedCard card in _cards) {
      card.front = _frontControllers[card.id]!.text.trim();
      card.back = _backControllers[card.id]!.text.trim();
      if (card.front.isEmpty || card.back.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Every card needs a front and a back.'),
            ),
          );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final DatabaseHelper db = DatabaseHelper.instance;
      final DateTime now = DateTime.now();
      final int deckId = await db.insertDeck(
        DeckModel(
          title: widget.deckTitle,
          sourceFilename: widget.sourceFilename,
          createdAt: now,
        ),
      );
      final List<FlashcardModel> cards = <FlashcardModel>[];
      for (final StagedCard card in _cards) {
        cards.add(
          FlashcardModel(
            deckId: deckId,
            front: card.front,
            back: card.back,
            tag: card.tag,
            sourcePage: card.sourcePage,
            fsrsJson: null,
            dueAt: now,
          ),
        );
      }
      await db.insertCards(cards);
      if (!mounted) {
        return;
      }
      await ref.read(libraryControllerProvider.notifier).refresh();
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Could not save deck: $error')),
        );
    }
  }

  void _discardDeck() {
    showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        final AppColors colors = Theme.of(dialogContext).extension<AppColors>()!;
        return AlertDialog(
          backgroundColor: colors.surfaceCard,
          title: const Text('Discard deck?'),
          content: const Text(
            'Unsaved staged cards will be lost.',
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
              child: const Text('Discard'),
            ),
          ],
        );
      },
    ).then((bool? confirmed) {
      if (confirmed == true && mounted) {
        Navigator.of(context).pop(false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _StagingHeader(
                    colors: colors,
                    text: text,
                    cardCount: _cards.length,
                    onBack: () => Navigator.of(context).maybePop(),
                    onSave: _saveDeck,
                    saving: _saving,
                  ),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _SourceBanner(
                    colors: colors,
                    text: text,
                    sourceFilename: widget.sourceFilename,
                  ),
                  const SizedBox(height: FolioSpacing.cardGap),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _cards.length,
                      itemBuilder: (BuildContext context, int index) {
                        final StagedCard card = _cards[index];
                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: FolioSpacing.cardGap,
                          ),
                          child: _StagedCardTile(
                            key: ValueKey<String>(card.id),
                            colors: colors,
                            text: text,
                            card: card,
                            frontController: _frontControllers[card.id]!,
                            backController: _backControllers[card.id]!,
                            onDiscard: () => _discardCard(card.id),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: FolioSpacing.cardGap),
                  _StagingFooter(
                    colors: colors,
                    text: text,
                    cardCount: _cards.length,
                    onAddCustom: _addCustomCard,
                    onDiscard: _discardDeck,
                  ),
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

class _StagingHeader extends StatelessWidget {
  const _StagingHeader({
    required this.colors,
    required this.text,
    required this.cardCount,
    required this.onBack,
    required this.onSave,
    required this.saving,
  });

  final AppColors colors;
  final TextTheme text;
  final int cardCount;
  final VoidCallback onBack;
  final VoidCallback onSave;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: onBack,
          tooltip: 'Navigate back',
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
                'Review ${_plural(cardCount, 'Draft')}',
                style: text.headlineMedium?.copyWith(
                  fontFamily: AppTheme.serifFamily,
                  fontWeight: FontWeight.w500,
                  height: 1.05,
                  color: colors.inkPrimary,
                ),
              ),
              const Eyebrow('Pre-save staged cards', letterSpacing: 2),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.check_circle, size: 18),
                const SizedBox(width: 6),
                Text(
                  'Save Deck ($cardCount)',
                  style: text.labelMedium?.copyWith(
                    color: colors.onAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _plural(int n, String singular) {
    if (n == 1) {
      return '$n $singular';
    }
    return '${singular}s';
  }
}

// -------------------------------------------------------------- source banner

class _SourceBanner extends StatelessWidget {
  const _SourceBanner({
    required this.colors,
    required this.text,
    required this.sourceFilename,
  });

  final AppColors colors;
  final TextTheme text;
  final String sourceFilename;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      color: colors.accentTint.withValues(alpha: 0.5),
      borderColor: colors.accentPrimary.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          Icon(Icons.auto_stories, size: 18, color: colors.accentOnTint),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: 'Extracted from ',
                    style: text.bodySmall?.copyWith(
                      color: colors.accentOnTint,
                    ),
                  ),
                  TextSpan(
                    text: sourceFilename,
                    style: text.bodySmall?.copyWith(
                      color: colors.accentOnTint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: ' • Tap any field to edit before saving',
                    style: text.bodySmall?.copyWith(
                      color: colors.accentOnTint.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- card tile

class _StagedCardTile extends StatelessWidget {
  const _StagedCardTile({
    super.key,
    required this.colors,
    required this.text,
    required this.card,
    required this.frontController,
    required this.backController,
    required this.onDiscard,
  });

  final AppColors colors;
  final TextTheme text;
  final StagedCard card;
  final TextEditingController frontController;
  final TextEditingController backController;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    return FolioCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (card.tag != null && card.tag!.isNotEmpty) ...<Widget>[
                PillTag(
                  label: card.tag!,
                  tone: PillTone.tint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  style: text.labelSmall,
                ),
                const SizedBox(width: 6),
              ],
              if (card.sourcePage != null)
                PillTag(
                  label: 'p. ${card.sourcePage}',
                  tone: PillTone.neutral,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  style: text.labelSmall,
                ),
              const Spacer(),
              PressableScale(
                onTap: onDiscard,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.borderHairline),
                  ),
                  child: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: colors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _Field(
            colors: colors,
            text: text,
            label: 'FRONT (QUESTION)',
            dotColor: colors.accentPrimary,
            controller: frontController,
            maxLines: 3,
          ),
          const SizedBox(height: 10),
          _Field(
            colors: colors,
            text: text,
            label: 'BACK (ANSWER)',
            dotColor: colors.accentDeep,
            controller: backController,
            maxLines: 4,
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.colors,
    required this.text,
    required this.label,
    required this.dotColor,
    required this.controller,
    required this.maxLines,
  });

  final AppColors colors;
  final TextTheme text;
  final String label;
  final Color dotColor;
  final TextEditingController controller;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: text.labelSmall?.copyWith(
                color: colors.inkSecondary,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          maxLines: maxLines,
          minLines: 2,
          style: text.bodyMedium?.copyWith(
            color: colors.inkPrimary,
            height: 1.45,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: colors.surfaceCard,
            contentPadding: const EdgeInsets.all(12),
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
      ],
    );
  }
}

// ------------------------------------------------------------------ footer

class _StagingFooter extends StatelessWidget {
  const _StagingFooter({
    required this.colors,
    required this.text,
    required this.cardCount,
    required this.onAddCustom,
    required this.onDiscard,
  });

  final AppColors colors;
  final TextTheme text;
  final int cardCount;
  final VoidCallback onAddCustom;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PressableScale(
          onTap: onAddCustom,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.borderHairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.add_circle,
                  size: 18,
                  color: colors.accentPrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  '+ Add Custom Card',
                  style: text.labelMedium?.copyWith(
                    color: colors.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: onDiscard,
            child: Text(
              'Discard Deck',
              style: text.labelMedium?.copyWith(color: colors.accentDeep),
            ),
          ),
        ),
      ],
    );
  }
}

