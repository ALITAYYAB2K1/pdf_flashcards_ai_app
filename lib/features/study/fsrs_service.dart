import 'dart:convert';
import 'dart:math' as math;

import 'package:fsrs/fsrs.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/flashcard_model.dart';

/// Thin, app-shaped wrapper around the `fsrs` scheduler.
///
/// * Creates fresh [Card] states for never-seen cards.
/// * Previews the next interval for all four ratings so the study bar can show
///   `1m / 12h / 3d / 7d`-style labels.
/// * Persists the updated FSRS state and a review log row in one go.
class FsrsService {
  FsrsService({Scheduler? scheduler, DatabaseHelper? database})
    : _scheduler = scheduler ?? _defaultScheduler(),
      _database = database ?? DatabaseHelper.instance;

  static final FsrsService instance = FsrsService();

  final Scheduler _scheduler;
  final DatabaseHelper _database;

  /// Two short learning steps keep the "Good" interval at 12h, matching the
  /// tactile study design, while remaining a genuine FSRS schedule.
  static Scheduler _defaultScheduler() {
    return Scheduler(
      learningSteps: const <Duration>[
        Duration(minutes: 1),
        Duration(hours: 12),
      ],
      relearningSteps: const <Duration>[Duration(minutes: 10)],
      enableFuzzing: false,
    );
  }

  /// Design-contract labels, used only if the scheduler cannot produce a
  /// preview (for example on a corrupted stored state).
  static const Map<Rating, Duration> _fallbackIntervals = <Rating, Duration>{
    Rating.again: Duration(minutes: 1),
    Rating.hard: Duration(hours: 12),
    Rating.good: Duration(days: 3),
    Rating.easy: Duration(days: 7),
  };

  static const Map<Rating, String> _fallbackLabels = <Rating, String>{
    Rating.again: '1m',
    Rating.hard: '12h',
    Rating.good: '3d',
    Rating.easy: '7d',
  };

  /// Decodes the stored FSRS state, or starts a brand-new card.
  Card cardFor(FlashcardModel card) {
    final String? raw = card.fsrsJson;
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return _decodeCard(decoded);
        }
        if (decoded is Map) {
          return _decodeCard(Map<String, dynamic>.from(decoded));
        }
      } on FormatException {
        // Fall through to a fresh card below.
      } on ArgumentError {
        // Fall through to a fresh card below.
      } on TypeError {
        // Fall through to a fresh card below.
      }
    }
    return Card(cardId: card.id ?? 0, due: card.dueAt.toUtc());
  }

  Card _decodeCard(Map<String, dynamic> json) {
    return Card(
      cardId: (json['cardId'] as num).toInt(),
      state: State.fromValue((json['state'] as num).toInt()),
      step: (json['step'] as num?)?.toInt(),
      stability: (json['stability'] as num?)?.toDouble(),
      difficulty: (json['difficulty'] as num?)?.toDouble(),
      due: DateTime.parse(json['due'] as String),
      lastReview: json['lastReview'] == null
          ? null
          : DateTime.parse(json['lastReview'] as String),
    );
  }

  /// Next interval per rating, relative to now.
  Map<Rating, Duration> previewIntervals(FlashcardModel card) {
    final DateTime now = DateTime.now().toUtc();
    final Card base = cardFor(card);
    final Map<Rating, Duration> intervals = <Rating, Duration>{};
    for (final Rating rating in Rating.values) {
      try {
        final Card next = _scheduler
            .reviewCard(base, rating, reviewDateTime: now)
            .card;
        intervals[rating] = next.due.difference(now);
      } catch (_) {
        intervals[rating] = _fallbackIntervals[rating]!;
      }
    }
    return intervals;
  }

  /// Compact human label: `1m`, `12h`, `3d`, `7d`, `3mo`, `1y`.
  String formatInterval(Duration duration) {
    final Duration d = duration.isNegative ? Duration.zero : duration;
    if (d.inMinutes < 60) {
      return '${math.max(1, d.inMinutes)}m';
    }
    if (d.inHours < 24) {
      return '${d.inHours}h';
    }
    final int days = d.inDays;
    if (days < 30) {
      return '${days}d';
    }
    if (days < 365) {
      return '${math.max(1, (days / 30).round())}mo';
    }
    return '${math.max(1, (days / 365).round())}y';
  }

  /// Ready-to-render labels for the four tonal rating buttons.
  Map<Rating, String> previewLabels(FlashcardModel card) {
    try {
      final Map<Rating, Duration> intervals = previewIntervals(card);
      return <Rating, String>{
        for (final MapEntry<Rating, Duration> entry in intervals.entries)
          entry.key: formatInterval(entry.value),
      };
    } catch (_) {
      return _fallbackLabels;
    }
  }

  /// Applies [rating], persists the new schedule and appends a review log.
  Future<FlashcardModel> rate(
    FlashcardModel card,
    Rating rating, {
    DateTime? now,
  }) async {
    final int? cardId = card.id;
    if (cardId == null) {
      throw ArgumentError('Cannot review a card that has not been persisted.');
    }

    final DateTime reviewedAt = (now ?? DateTime.now()).toUtc();
    final ({Card card, ReviewLog reviewLog}) result = _scheduler.reviewCard(
      cardFor(card),
      rating,
      reviewDateTime: reviewedAt,
    );

    final String json = jsonEncode(result.card.toMap());
    final DateTime dueAt = result.card.due.toLocal();

    await _database.updateCardSchedule(
      cardId: cardId,
      fsrsJson: json,
      dueAt: dueAt,
    );
    await _database.insertReviewLog(
      cardId: cardId,
      rating: rating.value,
      reviewedAt: reviewedAt.toLocal(),
    );

    return card.copyWith(fsrsJson: json, dueAt: dueAt);
  }
}
