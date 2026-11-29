/// Cloze-deletion helpers.
///
/// Authors write prompts as `A relation is in {{3NF}} when …`. The study card
/// shows `[…]` on the front and a sage-tinted answer on the back.
library;

final RegExp _clozePattern = RegExp(r'\{\{(.+?)\}\}', dotAll: true);

bool hasCloze(String text) => _clozePattern.hasMatch(text);

/// Front-of-card rendering: every deletion becomes `[...]`.
String clozePrompt(String text) => text.replaceAll(_clozePattern, '[...]');

/// Back-of-card rendering: ordered plain/highlighted runs.
List<ClozePart> clozeParts(String text) {
  final List<ClozePart> parts = <ClozePart>[];
  int cursor = 0;
  for (final RegExpMatch match in _clozePattern.allMatches(text)) {
    if (match.start > cursor) {
      parts.add(ClozePart(text.substring(cursor, match.start), false));
    }
    parts.add(ClozePart(match.group(1) ?? '', true));
    cursor = match.end;
  }
  if (cursor < text.length) {
    parts.add(ClozePart(text.substring(cursor), false));
  }
  if (parts.isEmpty) {
    parts.add(ClozePart(text, false));
  }
  return parts;
}

class ClozePart {
  const ClozePart(this.text, this.isAnswer);

  final String text;
  final bool isAnswer;
}
