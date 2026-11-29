/// A chapter deck imported from a PDF.
class DeckModel {
  const DeckModel({
    this.id,
    required this.title,
    required this.sourceFilename,
    required this.createdAt,
  });

  final int? id;
  final String title;
  final String sourceFilename;
  final DateTime createdAt;

  bool get isPersisted => id != null;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'title': title,
      'source_filename': sourceFilename,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  factory DeckModel.fromMap(Map<String, Object?> map) {
    return DeckModel(
      id: (map['id'] as num?)?.toInt(),
      title: (map['title'] as String?) ?? 'Untitled chapter',
      sourceFilename: (map['source_filename'] as String?) ?? 'Unknown source',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  DeckModel copyWith({
    int? id,
    String? title,
    String? sourceFilename,
    DateTime? createdAt,
  }) {
    return DeckModel(
      id: id ?? this.id,
      title: title ?? this.title,
      sourceFilename: sourceFilename ?? this.sourceFilename,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// A deck plus the aggregate numbers the Library Home cards display.
class DeckSummary {
  const DeckSummary({
    required this.deck,
    required this.totalCards,
    required this.dueCards,
    required this.masteredCards,
    this.topicTag,
    this.firstPage,
    this.lastPage,
  });

  final DeckModel deck;
  final int totalCards;
  final int dueCards;

  /// Cards that have been reviewed and are scheduled into the future.
  final int masteredCards;

  /// Most common card tag inside the deck, e.g. `CS 3410 • Module 04`.
  final String? topicTag;
  final int? firstPage;
  final int? lastPage;

  int get id => deck.id ?? -1;
  String get title => deck.title;
  String get sourceFilename => deck.sourceFilename;

  /// 0.0 – 1.0 mastery ratio used by the progress track.
  double get mastery {
    if (totalCards == 0) {
      return 0;
    }
    return (masteredCards / totalCards).clamp(0.0, 1.0);
  }

  int get masteryPercent => (mastery * 100).round();

  /// Rough session length at ~45 seconds per due card.
  int get estimatedMinutes {
    if (dueCards == 0) {
      return 1;
    }
    return (dueCards * 0.75).ceil();
  }

  /// `p. 112–148`, or null when the deck has no page metadata.
  String? get pageRange {
    final int? from = firstPage;
    final int? to = lastPage;
    if (from == null && to == null) {
      return null;
    }
    if (from == null) {
      return 'p. $to';
    }
    if (to == null || to == from) {
      return 'p. $from';
    }
    return 'p. $from–$to';
  }

  /// `Silberschatz Database Systems • p. 112–148`.
  String get sourceLabel {
    final String? pages = pageRange;
    final String file = sourceFilename.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    return pages == null ? file : '$file • $pages';
  }
}

/// Study activity used by the "Today's Focus" streak pill and rhythm dots.
class StudyActivity {
  const StudyActivity({
    required this.streakDays,
    required this.lastSevenDays,
    required this.reviewsToday,
  });

  const StudyActivity.empty()
    : streakDays = 0,
      lastSevenDays = const <bool>[
        false,
        false,
        false,
        false,
        false,
        false,
        false,
      ],
      reviewsToday = 0;

  final int streakDays;

  /// Index 0 is six days ago, index 6 is today.
  final List<bool> lastSevenDays;
  final int reviewsToday;
}
