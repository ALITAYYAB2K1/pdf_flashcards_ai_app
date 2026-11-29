import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/deck_model.dart';

/// Everything Library Home needs in one immutable snapshot.
class LibrarySnapshot {
  const LibrarySnapshot({required this.decks, required this.activity});

  const LibrarySnapshot.empty()
    : decks = const <DeckSummary>[],
      activity = const StudyActivity.empty();

  final List<DeckSummary> decks;
  final StudyActivity activity;

  bool get isEmpty => decks.isEmpty;

  int get dueToday =>
      decks.fold(0, (int sum, DeckSummary deck) => sum + deck.dueCards);

  int get totalCards =>
      decks.fold(0, (int sum, DeckSummary deck) => sum + deck.totalCards);

  int get activeDecks =>
      decks.where((DeckSummary deck) => deck.dueCards > 0).length;
}

enum DeckSort { due, newest }

class LibraryController extends AsyncNotifier<LibrarySnapshot> {
  DeckSort _sort = DeckSort.due;

  DeckSort get sort => _sort;

  @override
  Future<LibrarySnapshot> build() => _load();

  Future<LibrarySnapshot> _load() async {
    final DatabaseHelper db = DatabaseHelper.instance;
    final List<DeckSummary> decks = await db.loadDeckSummaries();
    final StudyActivity activity = await db.loadStudyActivity();
    return LibrarySnapshot(decks: _sorted(decks), activity: activity);
  }

  List<DeckSummary> _sorted(List<DeckSummary> decks) {
    final List<DeckSummary> copy = List<DeckSummary>.of(decks);
    switch (_sort) {
      case DeckSort.due:
        copy.sort((DeckSummary a, DeckSummary b) {
          final int byDue = b.dueCards.compareTo(a.dueCards);
          if (byDue != 0) {
            return byDue;
          }
          return b.deck.createdAt.compareTo(a.deck.createdAt);
        });
      case DeckSort.newest:
        copy.sort(
          (DeckSummary a, DeckSummary b) =>
              b.deck.createdAt.compareTo(a.deck.createdAt),
        );
    }
    return copy;
  }

  Future<void> refresh() async {
    state = const AsyncValue<LibrarySnapshot>.loading();
    state = await AsyncValue.guard<LibrarySnapshot>(_load);
  }

  void setSort(DeckSort sort) {
    if (_sort == sort) {
      return;
    }
    _sort = sort;
    final LibrarySnapshot? current = state.value;
    if (current == null) {
      return;
    }
    state = AsyncValue<LibrarySnapshot>.data(
      LibrarySnapshot(
        decks: _sorted(current.decks),
        activity: current.activity,
      ),
    );
  }

  Future<void> loadSampleChapter() async {
    await DatabaseHelper.instance.seedSampleChapter();
    await refresh();
  }

  Future<void> deleteDeck(int deckId) async {
    await DatabaseHelper.instance.deleteDeck(deckId);
    await refresh();
  }
}

final AsyncNotifierProvider<LibraryController, LibrarySnapshot>
libraryControllerProvider =
    AsyncNotifierProvider<LibraryController, LibrarySnapshot>(
      LibraryController.new,
    );
