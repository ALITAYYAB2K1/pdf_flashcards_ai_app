import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/deck_model.dart';
import '../models/flashcard_model.dart';
import 'sample_chapter.dart';

/// Offline-first SQLite store for decks, cards and review history.
///
/// A single connection is shared for the whole app process. All timestamps are
/// stored as epoch milliseconds in local time.
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _fileName = 'folio.db';
  static const int _schemaVersion = 1;

  Database? _db;
  Future<Database>? _pending;

  Future<Database> get database async {
    final Database? open = _db;
    if (open != null && open.isOpen) {
      return open;
    }
    final Future<Database> pending = _pending ??= _open();
    try {
      final Database db = await pending;
      _db = db;
      return db;
    } finally {
      _pending = null;
    }
  }

  Future<Database> _open() async {
    final String root = await getDatabasesPath();
    return openDatabase(
      p.join(root, _fileName),
      version: _schemaVersion,
      onConfigure: (Database db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createSchema,
    );
  }

  Future<void> _createSchema(Database db, int version) async {
    final Batch batch = db.batch();
    batch.execute('''
      CREATE TABLE decks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        source_filename TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE cards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        deck_id INTEGER NOT NULL,
        front TEXT NOT NULL,
        back TEXT NOT NULL,
        tag TEXT,
        source_page INTEGER,
        fsrs_json TEXT,
        due_at INTEGER NOT NULL,
        FOREIGN KEY (deck_id) REFERENCES decks (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('''
      CREATE TABLE review_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        card_id INTEGER NOT NULL,
        rating INTEGER NOT NULL,
        reviewed_at INTEGER NOT NULL,
        FOREIGN KEY (card_id) REFERENCES cards (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_cards_deck ON cards (deck_id)');
    batch.execute('CREATE INDEX idx_cards_due ON cards (due_at)');
    batch.execute('CREATE INDEX idx_logs_card ON review_logs (card_id)');
    batch.execute(
      'CREATE INDEX idx_logs_reviewed ON review_logs (reviewed_at)',
    );
    await batch.commit(noResult: true);
  }

  // ---------------------------------------------------------------- decks

  Future<int> insertDeck(DeckModel deck) async {
    final Database db = await database;
    return db.insert('decks', deck.toMap());
  }

  Future<List<DeckModel>> loadDecks() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'decks',
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(DeckModel.fromMap).toList();
  }

  Future<bool> hasDecks() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM decks',
    );
    return ((rows.first['n'] as num?)?.toInt() ?? 0) > 0;
  }

  Future<void> deleteDeck(int deckId) async {
    final Database db = await database;
    await db.transaction((Transaction txn) async {
      await txn.delete(
        'review_logs',
        where: 'card_id IN (SELECT id FROM cards WHERE deck_id = ?)',
        whereArgs: <Object?>[deckId],
      );
      await txn.delete(
        'cards',
        where: 'deck_id = ?',
        whereArgs: <Object?>[deckId],
      );
      await txn.delete('decks', where: 'id = ?', whereArgs: <Object?>[deckId]);
    });
  }

  /// Decks with their due / mastered counts and page range, most due first.
  Future<List<DeckSummary>> loadDeckSummaries({DateTime? now}) async {
    final Database db = await database;
    final int cutoff = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT
        d.id,
        d.title,
        d.source_filename,
        d.created_at,
        COUNT(c.id) AS total_cards,
        COALESCE(SUM(CASE WHEN c.due_at <= ? THEN 1 ELSE 0 END), 0) AS due_cards,
        COALESCE(SUM(CASE WHEN c.fsrs_json IS NOT NULL AND c.due_at > ? THEN 1 ELSE 0 END), 0)
          AS mastered_cards,
        MIN(c.source_page) AS first_page,
        MAX(c.source_page) AS last_page,
        (
          SELECT c2.tag
          FROM cards c2
          WHERE c2.deck_id = d.id AND c2.tag IS NOT NULL AND c2.tag <> ''
          GROUP BY c2.tag
          ORDER BY COUNT(*) DESC, c2.tag ASC
          LIMIT 1
        ) AS topic_tag
      FROM decks d
      LEFT JOIN cards c ON c.deck_id = d.id
      GROUP BY d.id, d.title, d.source_filename, d.created_at
      ORDER BY d.created_at DESC
      ''',
      <Object?>[cutoff, cutoff],
    );

    final List<DeckSummary> summaries = rows.map((Map<String, Object?> row) {
      return DeckSummary(
        deck: DeckModel.fromMap(row),
        totalCards: (row['total_cards'] as num?)?.toInt() ?? 0,
        dueCards: (row['due_cards'] as num?)?.toInt() ?? 0,
        masteredCards: (row['mastered_cards'] as num?)?.toInt() ?? 0,
        topicTag: row['topic_tag'] as String?,
        firstPage: (row['first_page'] as num?)?.toInt(),
        lastPage: (row['last_page'] as num?)?.toInt(),
      );
    }).toList();

    summaries.sort((DeckSummary a, DeckSummary b) {
      final int byDue = b.dueCards.compareTo(a.dueCards);
      if (byDue != 0) {
        return byDue;
      }
      return b.deck.createdAt.compareTo(a.deck.createdAt);
    });
    return summaries;
  }

  // ---------------------------------------------------------------- cards

  Future<int> insertCard(FlashcardModel card) async {
    final Database db = await database;
    return db.insert('cards', card.toMap());
  }

  Future<void> insertCards(Iterable<FlashcardModel> cards) async {
    final Database db = await database;
    final Batch batch = db.batch();
    for (final FlashcardModel card in cards) {
      batch.insert('cards', card.toMap());
    }
    await batch.commit(noResult: true);
  }

  Future<List<FlashcardModel>> loadAllCards() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'cards',
      orderBy: 'deck_id ASC, source_page ASC, id ASC',
    );
    return rows.map(FlashcardModel.fromMap).toList();
  }

  /// Rewrites the editable fields of an existing card (including FSRS state).
  Future<void> updateCard(FlashcardModel card) async {
    final int? id = card.id;
    if (id == null) {
      return;
    }
    final Database db = await database;
    await db.update(
      'cards',
      card.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> deleteCard(int cardId) async {
    final Database db = await database;
    await db.transaction((Transaction txn) async {
      await txn.delete(
        'review_logs',
        where: 'card_id = ?',
        whereArgs: <Object?>[cardId],
      );
      await txn.delete('cards', where: 'id = ?', whereArgs: <Object?>[cardId]);
    });
  }

  Future<int> countDueCards({int? deckId, DateTime? now}) async {
    final Database db = await database;
    final int cutoff = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final StringBuffer where = StringBuffer('due_at <= ?');
    final List<Object?> args = <Object?>[cutoff];
    if (deckId != null) {
      where.write(' AND deck_id = ?');
      args.add(deckId);
    }
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM cards WHERE $where',
      args,
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  Future<List<FlashcardModel>> loadDueCards({
    int? deckId,
    DateTime? now,
  }) async {
    final Database db = await database;
    final int cutoff = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final StringBuffer where = StringBuffer('due_at <= ?');
    final List<Object?> args = <Object?>[cutoff];
    if (deckId != null) {
      where.write(' AND deck_id = ?');
      args.add(deckId);
    }
    final List<Map<String, Object?>> rows = await db.query(
      'cards',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'due_at ASC, id ASC',
    );
    return rows.map(FlashcardModel.fromMap).toList();
  }

  Future<List<FlashcardModel>> loadDeckCards(int deckId) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'cards',
      where: 'deck_id = ?',
      whereArgs: <Object?>[deckId],
      orderBy: 'source_page ASC, id ASC',
    );
    return rows.map(FlashcardModel.fromMap).toList();
  }

  Future<void> updateCardSchedule({
    required int cardId,
    required String fsrsJson,
    required DateTime dueAt,
  }) async {
    final Database db = await database;
    await db.update(
      'cards',
      <String, Object?>{
        'fsrs_json': fsrsJson,
        'due_at': dueAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[cardId],
    );
  }

  // ---------------------------------------------------------- review logs

  Future<int> insertReviewLog({
    required int cardId,
    required int rating,
    required DateTime reviewedAt,
  }) async {
    final Database db = await database;
    return db.insert('review_logs', <String, Object?>{
      'card_id': cardId,
      'rating': rating,
      'reviewed_at': reviewedAt.millisecondsSinceEpoch,
    });
  }

  /// Consecutive-day streak plus the last seven days of activity.
  Future<StudyActivity> loadStudyActivity({DateTime? now}) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'review_logs',
      columns: <String>['reviewed_at'],
      orderBy: 'reviewed_at DESC',
      limit: 4000,
    );

    final Set<DateTime> days = <DateTime>{};
    for (final Map<String, Object?> row in rows) {
      final int ms = (row['reviewed_at'] as num?)?.toInt() ?? 0;
      if (ms == 0) {
        continue;
      }
      final DateTime stamp = DateTime.fromMillisecondsSinceEpoch(ms);
      days.add(DateTime(stamp.year, stamp.month, stamp.day));
    }

    final DateTime today = _dayOf(now ?? DateTime.now());

    DateTime cursor = days.contains(today)
        ? today
        : DateTime(today.year, today.month, today.day - 1);
    int streak = 0;
    while (days.contains(cursor)) {
      streak++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }

    final List<bool> week = List<bool>.generate(7, (int index) {
      final int offset = 6 - index;
      return days.contains(
        DateTime(today.year, today.month, today.day - offset),
      );
    });

    return StudyActivity(
      streakDays: streak,
      lastSevenDays: week,
      reviewsToday: days.contains(today)
          ? rows.where((Map<String, Object?> row) {
              final int ms = (row['reviewed_at'] as num?)?.toInt() ?? 0;
              if (ms == 0) {
                return false;
              }
              final DateTime stamp = DateTime.fromMillisecondsSinceEpoch(ms);
              return stamp.year == today.year &&
                  stamp.month == today.month &&
                  stamp.day == today.day;
            }).length
          : 0,
    );
  }

  static DateTime _dayOf(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  // --------------------------------------------------------------- seeding

  Future<int> seedSampleChapter() async {
    final Database db = await database;
    return seedSampleChapterInto(db);
  }

  Future<void> close() async {
    final Database? db = _db;
    _db = null;
    await db?.close();
  }
}
