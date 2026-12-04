/// Deck browser and manual card editor.
///
/// Tap any deck card in [LibraryScreen] to open this screen: search, filter by
/// topic tag, inspect every card with its FSRS due date, edit or delete a card
/// inline, add a new Q&A / cloze card, or cram-practice the whole deck without
/// touching the FSRS schedule.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/flashcard_model.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/cloze_text.dart';
import '../../core/widgets/folio_ui.dart';
import '../study/study_screen.dart';
import 'library_controller.dart';

class DeckDetailScreen extends ConsumerStatefulWidget {
  const DeckDetailScreen({
    super.key,
    required this.deckId,
    required this.deckTitle,
  });

  final int deckId;
  final String deckTitle;

  @override
  ConsumerState<DeckDetailScreen> createState() => _DeckDetailScreenState();
}

class _DeckDetailScreenState extends ConsumerState<DeckDetailScreen> {
  final TextEditingController _search = TextEditingController();

  List<FlashcardModel> _cards = const <FlashcardModel>[];
  bool _loading = true;
  Object? _error;
  String _query = '';
  String? _selectedTag;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<FlashcardModel> cards = await DatabaseHelper.instance
          .loadDeckCards(widget.deckId);
      if (!mounted) {
        return;
      }
      setState(() {
        _cards = cards;
        if (_selectedTag != null &&
            !cards.any((FlashcardModel card) => card.tag == _selectedTag)) {
          _selectedTag = null;
        }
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

  List<String> get _tags {
    final Set<String> tags = <String>{};
    for (final FlashcardModel card in _cards) {
      final String? tag = card.tag?.trim();
      if (tag != null && tag.isNotEmpty) {
        tags.add(tag);
      }
    }
    final List<String> sorted = tags.toList()..sort();
    return sorted;
  }

  List<FlashcardModel> get _filteredCards {
    final String query = _query.trim().toLowerCase();
    return _cards
        .where((FlashcardModel card) {
          final bool matchesTag =
              _selectedTag == null || card.tag == _selectedTag;
          if (!matchesTag) {
            return false;
          }
          if (query.isEmpty) {
            return true;
          }
          return card.front.toLowerCase().contains(query) ||
              card.back.toLowerCase().contains(query) ||
              (card.tag?.toLowerCase().contains(query) ?? false);
        })
        .toList(growable: false);
  }

  Future<void> _openEditor({FlashcardModel? card}) async {
    final FlashcardModel? result = await showModalBottomSheet<FlashcardModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.colors.surfaceCard,
      builder: (BuildContext _) =>
          _CardEditorSheet(deckId: widget.deckId, card: card),
    );
    if (result == null || !mounted) {
      return;
    }
    if (result.id == null) {
      await DatabaseHelper.instance.insertCard(result);
    } else {
      await DatabaseHelper.instance.updateCard(result);
    }
    await _load();
    if (!mounted) {
      return;
    }
    await ref.read(libraryControllerProvider.notifier).refresh();
  }

  Future<void> _deleteCard(FlashcardModel card) async {
    final int? id = card.id;
    if (id == null) {
      return;
    }
    final AppColors colors = context.colors;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: colors.surfaceCard,
          title: const Text('Delete this card?'),
          content: Text(
            'The card and its review history will be removed from '
            '“${widget.deckTitle}”.',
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
    await DatabaseHelper.instance.deleteCard(id);
    await _load();
    if (!mounted) {
      return;
    }
    await ref.read(libraryControllerProvider.notifier).refresh();
  }

  Future<void> _practiceAll() async {
    if (_cards.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Add a card before practicing this deck.'),
            backgroundColor: context.colors.surfaceElevated,
          ),
        );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => StudyScreen(
          deckId: widget.deckId,
          deckTitle: widget.deckTitle,
          cram: true,
        ),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final List<FlashcardModel> filtered = _filteredCards;

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FolioSpacing.maxContentWidth,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                FolioSpacing.screen,
                6,
                FolioSpacing.screen,
                MediaQuery.paddingOf(context).bottom + 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _DeckHeader(
                    colors: colors,
                    title: widget.deckTitle,
                    cardCount: _cards.length,
                    onBack: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: 10),
                  _SearchField(
                    colors: colors,
                    controller: _search,
                    onChanged: (String value) => setState(() => _query = value),
                  ),
                  if (_tags.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    _TagFilterBar(
                      colors: colors,
                      tags: _tags,
                      selected: _selectedTag,
                      onSelected: (String? tag) =>
                          setState(() => _selectedTag = tag),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Expanded(child: _buildList(context, filtered)),
                  const SizedBox(height: 10),
                  _DeckActions(
                    colors: colors,
                    text: text,
                    onAdd: () => _openEditor(),
                    onPractice: _practiceAll,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, List<FlashcardModel> filtered) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    if (_loading) {
      return Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: colors.accentPrimary,
          ),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: FolioCard(
          borderColor: colors.accentDeep,
          padding: const EdgeInsets.all(18),
          child: Text(
            'Could not load these cards.\n$_error',
            style: text.bodySmall?.copyWith(color: colors.inkSecondary),
          ),
        ),
      );
    }

    if (filtered.isEmpty) {
      return Center(
        child: FolioCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                _cards.isEmpty ? Icons.note_add : Icons.search,
                size: 22,
                color: colors.inkSecondary,
              ),
              const SizedBox(height: 8),
              Text(
                _cards.isEmpty
                    ? 'This deck has no cards yet.'
                    : 'No cards match your search or tag filter.',
                style: text.bodyMedium?.copyWith(color: colors.inkSecondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: filtered.length,
      separatorBuilder: (BuildContext _, int _) =>
          const SizedBox(height: FolioSpacing.cardGap),
      itemBuilder: (BuildContext context, int index) {
        final FlashcardModel card = filtered[index];
        return _DeckCardTile(
          card: card,
          onEdit: () => _openEditor(card: card),
          onDelete: () => _deleteCard(card),
        );
      },
    );
  }
}

// -------------------------------------------------------------------- header

class _DeckHeader extends StatelessWidget {
  const _DeckHeader({
    required this.colors,
    required this.title,
    required this.cardCount,
    required this.onBack,
  });

  final AppColors colors;
  final String title;
  final int cardCount;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: onBack,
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
                title,
                style: text.headlineSmall?.copyWith(
                  fontFamily: AppTheme.serifFamily,
                  fontWeight: FontWeight.w500,
                  height: 1.1,
                  color: colors.inkPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Eyebrow('Deck Browser · $cardCount cards', letterSpacing: 1.2),
            ],
          ),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------- search

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.colors,
    required this.controller,
    required this.onChanged,
  });

  final AppColors colors;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: text.bodyMedium?.copyWith(color: colors.inkPrimary),
      decoration: InputDecoration(
        hintText: 'Search fronts, backs and tags…',
        hintStyle: text.bodyMedium?.copyWith(color: colors.inkSecondary),
        prefixIcon: Icon(Icons.search, size: 18, color: colors.inkSecondary),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
                icon: Icon(Icons.close, size: 16, color: colors.inkSecondary),
              ),
        filled: true,
        fillColor: colors.surfaceCard,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accentPrimary),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- tag filter

class _TagFilterBar extends StatelessWidget {
  const _TagFilterBar({
    required this.colors,
    required this.tags,
    required this.selected,
    required this.onSelected,
  });

  final AppColors colors;
  final List<String> tags;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SizedBox(
      height: 32,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          _FilterPill(
            label: 'All topics',
            active: selected == null,
            colors: colors,
            text: text,
            onTap: () => onSelected(null),
          ),
          for (final String tag in tags) ...<Widget>[
            const SizedBox(width: 8),
            _FilterPill(
              label: tag,
              active: selected == tag,
              colors: colors,
              text: text,
              onTap: () => onSelected(selected == tag ? null : tag),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.active,
    required this.colors,
    required this.text,
    required this.onTap,
  });

  final String label;
  final bool active;
  final AppColors colors;
  final TextTheme text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      scale: 0.96,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? colors.accentTint : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(
            color: active ? colors.accentPrimary : colors.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: text.labelSmall?.copyWith(
            color: active ? colors.accentOnTint : colors.inkSecondary,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- card tile

class _DeckCardTile extends StatelessWidget {
  const _DeckCardTile({
    required this.card,
    required this.onEdit,
    required this.onDelete,
  });

  final FlashcardModel card;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool cloze = hasCloze(card.front);

    return FolioCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (card.tag != null && card.tag!.trim().isNotEmpty)
                Flexible(
                  child: PillTag(
                    label: card.tag!,
                    tone: PillTone.tint,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    style: text.labelSmall,
                  ),
                )
              else
                Eyebrow(cloze ? 'Cloze card' : 'Q&A card'),
              if (cloze) ...<Widget>[
                const SizedBox(width: 6),
                PillTag(
                  label: 'Cloze',
                  tone: PillTone.neutral,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  style: text.labelSmall,
                ),
              ],
              const Spacer(),
              Text(
                _formatDue(card.dueAt),
                style: text.labelSmall?.copyWith(
                  color: card.isDue() ? colors.accentDeep : colors.inkSecondary,
                  fontWeight: card.isDue() ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            cloze ? clozePrompt(card.front) : card.front,
            style: text.titleMedium?.copyWith(
              color: colors.inkPrimary,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            cloze ? clozePrompt(card.back) : card.back,
            style: text.bodySmall?.copyWith(
              color: colors.inkSecondary,
              height: 1.45,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Icon(Icons.menu_book, size: 13, color: colors.inkSecondary),
              const SizedBox(width: 4),
              Text(
                card.sourcePage == null ? 'No page' : 'Page ${card.sourcePage}',
                style: text.labelSmall?.copyWith(color: colors.inkSecondary),
              ),
              const Spacer(),
              _InlineAction(
                icon: Icons.edit_outlined,
                label: 'Edit',
                onTap: onEdit,
              ),
              const SizedBox(width: 6),
              _InlineAction(
                icon: Icons.delete_outline,
                label: 'Delete',
                onTap: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineAction extends StatelessWidget {
  const _InlineAction({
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
      scale: 0.95,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.borderHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: colors.inkSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: text.labelSmall?.copyWith(
                color: colors.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- actions

class _DeckActions extends StatelessWidget {
  const _DeckActions({
    required this.colors,
    required this.text,
    required this.onAdd,
    required this.onPractice,
  });

  final AppColors colors;
  final TextTheme text;
  final VoidCallback onAdd;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Card'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.accentPrimary,
                side: BorderSide(color: colors.accentPrimary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton.icon(
              onPressed: onPractice,
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('Practice All'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.accentPrimary,
                foregroundColor: colors.onAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- card editor

class _CardEditorSheet extends StatefulWidget {
  const _CardEditorSheet({required this.deckId, this.card});

  final int deckId;
  final FlashcardModel? card;

  @override
  State<_CardEditorSheet> createState() => _CardEditorSheetState();
}

class _CardEditorSheetState extends State<_CardEditorSheet> {
  late final TextEditingController _front = TextEditingController(
    text: widget.card?.front ?? '',
  );
  late final TextEditingController _back = TextEditingController(
    text: widget.card?.back ?? '',
  );
  late final TextEditingController _tag = TextEditingController(
    text: widget.card?.tag ?? '',
  );
  late final TextEditingController _page = TextEditingController(
    text: widget.card?.sourcePage?.toString() ?? '',
  );

  late bool _cloze = widget.card != null && hasCloze(widget.card!.front);
  String? _error;

  @override
  void dispose() {
    _front.dispose();
    _back.dispose();
    _tag.dispose();
    _page.dispose();
    super.dispose();
  }

  void _save() {
    final String front = _front.text.trim();
    final String back = _back.text.trim();
    if (front.isEmpty) {
      setState(() => _error = 'Add the front prompt before saving.');
      return;
    }
    if (_cloze && !hasCloze(front)) {
      setState(
        () => _error =
            'Cloze cards need a {{hidden answer}} somewhere in the prompt.',
      );
      return;
    }
    if (!_cloze && back.isEmpty) {
      setState(() => _error = 'Add the answer on the back of the card.');
      return;
    }

    final String finalBack = _cloze && back.isEmpty ? front : back;
    final String tag = _tag.text.trim();
    final int? page = int.tryParse(_page.text.trim());

    Navigator.of(context).pop(
      FlashcardModel(
        id: widget.card?.id,
        deckId: widget.deckId,
        front: front,
        back: finalBack,
        tag: tag.isEmpty ? null : tag,
        sourcePage: page,
        fsrsJson: widget.card?.fsrsJson,
        dueAt: widget.card?.dueAt ?? DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Eyebrow(widget.card == null ? 'New card' : 'Edit card'),
            const SizedBox(height: 2),
            Text(
              widget.card == null ? 'Add to deck' : 'Update card',
              style: text.headlineSmall,
            ),
            const SizedBox(height: 12),
            _TypeSelector(
              colors: colors,
              text: text,
              cloze: _cloze,
              onChanged: (bool value) => setState(() {
                _cloze = value;
                _error = null;
              }),
            ),
            const SizedBox(height: 12),
            _EditorField(
              colors: colors,
              text: text,
              controller: _front,
              label: _cloze ? 'Cloze prompt' : 'Front / question',
              hint: _cloze
                  ? 'A relation is in {{3NF}} when…'
                  : 'What does this concept mean?',
              minLines: 2,
            ),
            const SizedBox(height: 10),
            _EditorField(
              colors: colors,
              text: text,
              controller: _back,
              label: _cloze ? 'Answer detail (optional)' : 'Back / answer',
              hint: _cloze
                  ? 'Defaults to the prompt with its hidden answers.'
                  : 'The explanation shown after flipping.',
              minLines: 3,
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: _EditorField(
                    colors: colors,
                    text: text,
                    controller: _tag,
                    label: 'Topic tag',
                    hint: 'Normalization',
                    minLines: 1,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 104,
                  child: _EditorField(
                    colors: colors,
                    text: text,
                    controller: _page,
                    label: 'Page',
                    hint: '112',
                    keyboardType: TextInputType.number,
                    minLines: 1,
                  ),
                ),
              ],
            ),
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
                    Icon(
                      Icons.error_outline,
                      size: 16,
                      color: colors.accentDeep,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: text.bodySmall?.copyWith(
                          color: colors.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accentPrimary,
                  foregroundColor: colors.onAccent,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  ),
                ),
                child: Text(widget.card == null ? 'Add Card' : 'Save Changes'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeSelector extends StatelessWidget {
  const _TypeSelector({
    required this.colors,
    required this.text,
    required this.cloze,
    required this.onChanged,
  });

  final AppColors colors;
  final TextTheme text;
  final bool cloze;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _TypePill(
            colors: colors,
            text: text,
            label: 'Q&A',
            active: !cloze,
            onTap: () => onChanged(false),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TypePill(
            colors: colors,
            text: text,
            label: 'Cloze',
            active: cloze,
            onTap: () => onChanged(true),
          ),
        ),
      ],
    );
  }
}

class _TypePill extends StatelessWidget {
  const _TypePill({
    required this.colors,
    required this.text,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final AppColors colors;
  final TextTheme text;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? colors.accentTint : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? colors.accentPrimary : colors.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: text.labelMedium?.copyWith(
            color: active ? colors.accentOnTint : colors.inkSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _EditorField extends StatelessWidget {
  const _EditorField({
    required this.colors,
    required this.text,
    required this.controller,
    required this.label,
    required this.hint,
    this.minLines = 1,
    this.keyboardType,
  });

  final AppColors colors;
  final TextTheme text;
  final TextEditingController controller;
  final String label;
  final String hint;
  final int minLines;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: text.labelSmall?.copyWith(
            color: colors.inkSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          minLines: minLines,
          maxLines: minLines == 1 ? 1 : 6,
          keyboardType: keyboardType,
          style: text.bodyMedium?.copyWith(color: colors.inkPrimary),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: text.bodySmall?.copyWith(color: colors.inkSecondary),
            filled: true,
            fillColor: colors.surfaceElevated,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: colors.borderHairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: colors.borderHairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: colors.accentPrimary),
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- helpers

const List<String> _monthNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDue(DateTime due) {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(due.year, due.month, due.day);
  if (due.isBefore(now)) {
    return 'Due now';
  }
  final int diff = day.difference(today).inDays;
  if (diff <= 0) {
    return 'Due today';
  }
  if (diff == 1) {
    return 'Due tomorrow';
  }
  if (diff < 7) {
    return 'Due in $diff days';
  }
  return 'Due ${_monthNames[due.month - 1]} ${due.day}';
}
