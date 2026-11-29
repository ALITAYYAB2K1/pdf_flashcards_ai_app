import 'dart:convert';

import 'package:fsrs/fsrs.dart';
import 'package:sqflite/sqflite.dart';

import '../models/deck_model.dart';
import '../models/flashcard_model.dart';

/// Seeds one realistic chapter deck so the app can be exercised without a PDF.
///
/// The deck mixes never-seen cards (due now) with already-scheduled cards so
/// the mastery track, due badge and FSRS intervals all look alive on first run.
Future<int> seedSampleChapterInto(Database db) async {
  final DateTime now = DateTime.now();
  final int deckId = await db.insert(
    'decks',
    DeckModel(
      title: 'Chapter 4: Database Normalization',
      sourceFilename: 'Silberschatz Database Systems.pdf',
      createdAt: now,
    ).toMap(),
  );

  const List<_SampleCard> cards = <_SampleCard>[
    _SampleCard(
      tag: 'Normalization',
      page: 112,
      front:
          'Under what condition does a decomposition of relation {{R}} into '
          '({{R₁}}, {{R₂}}) guarantee a lossless join?',
      back:
          'At least one of the dependencies {{R₁ ∩ R₂ → R₁}} or '
          '{{R₁ ∩ R₂ → R₂}} must hold in F⁺ — the common attributes must '
          'form a superkey of at least one sub-relation.',
    ),
    _SampleCard(
      tag: 'Normalization',
      page: 116,
      front:
          'A relation is in {{3NF}} when for every non-trivial dependency '
          '{{X → A}}, either X is a {{superkey}} or A is a {{prime attribute}}.',
      back:
          '{{3NF}} relaxes {{BCNF}} by allowing a non-superkey determinant when '
          'the dependent attribute belongs to some {{candidate key}}. That '
          'keeps the decomposition {{dependency preserving}}.',
    ),
    _SampleCard(
      tag: 'Normalization',
      page: 120,
      front:
          'A relation is in {{BCNF}} when every non-trivial functional '
          'dependency {{X → A}} has X as a {{superkey}}.',
      back:
          '{{BCNF}} removes every redundancy caused by functional dependencies, '
          'but a BCNF decomposition is not always {{dependency preserving}}.',
    ),
    _SampleCard(
      tag: 'Normalization',
      page: 124,
      front: 'Which three rules form {{Armstrong\'s axioms}}?',
      back:
          '{{Reflexivity}} (if Y ⊆ X then X → Y), {{augmentation}} '
          '(X → Y implies XZ → YZ) and {{transitivity}} (X → Y and Y → Z '
          'imply X → Z).',
      scheduledInDays: 2,
      stability: 6.4,
      difficulty: 5.1,
      lastReviewDaysAgo: 2,
    ),
    _SampleCard(
      tag: 'Decomposition',
      page: 130,
      front: 'The {{closure}} F⁺ of a dependency set F is …',
      back:
          'the set of all functional dependencies logically implied by F. It '
          'is the tool used to test whether a proposed decomposition preserves '
          'every original dependency.',
      scheduledInDays: 5,
      stability: 14.2,
      difficulty: 4.6,
      lastReviewDaysAgo: 4,
    ),
    _SampleCard(
      tag: 'Decomposition',
      page: 134,
      front: 'A decomposition is {{lossless}} when …',
      back:
          'the natural join of the fragments reproduces exactly the original '
          'relation — no tuple is lost and none is invented. A {{lossy}} '
          'decomposition silently adds spurious tuples.',
      scheduledInDays: 9,
      stability: 24.5,
      difficulty: 4.2,
      lastReviewDaysAgo: 6,
    ),
    _SampleCard(
      tag: 'Decomposition',
      page: 138,
      front: 'A {{minimal cover}} is a dependency set that …',
      back:
          'is {{equivalent to F}}, contains {{no redundant dependency}}, and '
          'has a {{single attribute}} on the left-hand side of every '
          'dependency.',
      scheduledInDays: 14,
      stability: 41.0,
      difficulty: 3.8,
      lastReviewDaysAgo: 9,
    ),
    _SampleCard(
      tag: 'Denormalization',
      page: 141,
      front: '{{Denormalization}} trades …',
      back:
          'normal-form purity for {{read performance}}: duplicated columns and '
          'pre-joined tables cut expensive joins in analytical workloads at '
          'the cost of {{update anomalies}}.',
      scheduledInDays: 21,
      stability: 63.0,
      difficulty: 3.2,
      lastReviewDaysAgo: 12,
    ),
  ];

  for (int i = 0; i < cards.length; i++) {
    final _SampleCard spec = cards[i];
    final int cardId = await db.insert(
      'cards',
      FlashcardModel(
        deckId: deckId,
        front: spec.front,
        back: spec.back,
        tag: spec.tag,
        sourcePage: spec.page,
        dueAt: now.subtract(Duration(minutes: 15 + i * 7)),
      ).toMap(),
    );

    final int? scheduledInDays = spec.scheduledInDays;
    if (scheduledInDays == null) {
      continue;
    }

    final DateTime due = DateTime(
      now.year,
      now.month,
      now.day + scheduledInDays,
      9,
    );
    final Card scheduled = Card(
      cardId: cardId,
      state: State.review,
      stability: spec.stability,
      difficulty: spec.difficulty,
      due: due.toUtc(),
      lastReview: now
          .subtract(Duration(days: spec.lastReviewDaysAgo ?? 3))
          .toUtc(),
    );

    await db.update(
      'cards',
      <String, Object?>{
        'fsrs_json': jsonEncode(scheduled.toMap()),
        'due_at': due.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[cardId],
    );
  }

  return deckId;
}

class _SampleCard {
  const _SampleCard({
    required this.tag,
    required this.page,
    required this.front,
    required this.back,
    this.scheduledInDays,
    this.stability,
    this.difficulty,
    this.lastReviewDaysAgo,
  });

  final String tag;
  final int page;
  final String front;
  final String back;

  /// Null means the card has never been reviewed and is due immediately.
  final int? scheduledInDays;
  final double? stability;
  final double? difficulty;
  final int? lastReviewDaysAgo;
}
