/// A single index card belonging to a [DeckModel].
///
/// [front] and [back] may contain cloze markers written as `{{answer}}`.
class FlashcardModel {
  const FlashcardModel({
    this.id,
    required this.deckId,
    required this.front,
    required this.back,
    this.tag,
    this.sourcePage,
    this.fsrsJson,
    required this.dueAt,
  });

  final int? id;
  final int deckId;
  final String front;
  final String back;
  final String? tag;
  final int? sourcePage;

  /// Serialized `fsrs.Card` state. Null means the card has never been seen.
  final String? fsrsJson;
  final DateTime dueAt;

  bool get isNew => fsrsJson == null;

  bool isDue([DateTime? now]) => !dueAt.isAfter(now ?? DateTime.now());

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'deck_id': deckId,
      'front': front,
      'back': back,
      'tag': tag,
      'source_page': sourcePage,
      'fsrs_json': fsrsJson,
      'due_at': dueAt.millisecondsSinceEpoch,
    };
  }

  factory FlashcardModel.fromMap(Map<String, Object?> map) {
    return FlashcardModel(
      id: (map['id'] as num?)?.toInt(),
      deckId: (map['deck_id'] as num?)?.toInt() ?? -1,
      front: (map['front'] as String?) ?? '',
      back: (map['back'] as String?) ?? '',
      tag: map['tag'] as String?,
      sourcePage: (map['source_page'] as num?)?.toInt(),
      fsrsJson: map['fsrs_json'] as String?,
      dueAt: DateTime.fromMillisecondsSinceEpoch(
        (map['due_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  FlashcardModel copyWith({
    int? id,
    int? deckId,
    String? front,
    String? back,
    String? tag,
    int? sourcePage,
    String? fsrsJson,
    DateTime? dueAt,
  }) {
    return FlashcardModel(
      id: id ?? this.id,
      deckId: deckId ?? this.deckId,
      front: front ?? this.front,
      back: back ?? this.back,
      tag: tag ?? this.tag,
      sourcePage: sourcePage ?? this.sourcePage,
      fsrsJson: fsrsJson ?? this.fsrsJson,
      dueAt: dueAt ?? this.dueAt,
    );
  }
}
