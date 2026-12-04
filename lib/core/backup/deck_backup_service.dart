/// Offline JSON backup for Folio decks.
///
/// The export payload is a plain UTF-8 JSON document containing every deck and
/// card, including the serialized FSRS state and due timestamps, so a backup can
/// be restored on any device without an account or network connection.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';
import '../models/deck_model.dart';
import '../models/flashcard_model.dart';

/// Raised when a picked file is not a Folio JSON backup.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Summary of a successful restore.
class BackupImportResult {
  const BackupImportResult({required this.decks, required this.cards});

  final int decks;
  final int cards;
}

class DeckBackupService {
  const DeckBackupService();

  static const int formatVersion = 1;

  /// Builds the JSON document for every deck currently on the device.
  Future<String> buildJson() async {
    final DatabaseHelper database = DatabaseHelper.instance;
    final List<DeckModel> decks = await database.loadDecks();
    final List<FlashcardModel> cards = await database.loadAllCards();

    final Map<int?, List<FlashcardModel>> cardsByDeck =
        <int?, List<FlashcardModel>>{};
    for (final FlashcardModel card in cards) {
      cardsByDeck.putIfAbsent(card.deckId, () => <FlashcardModel>[]).add(card);
    }

    final Map<String, Object?> payload = <String, Object?>{
      'app': 'Folio',
      'format': 'folio-deck-backup',
      'version': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'decks': <Map<String, Object?>>[
        for (final DeckModel deck in decks)
          <String, Object?>{
            'title': deck.title,
            'sourceFilename': deck.sourceFilename,
            'createdAt': deck.createdAt.millisecondsSinceEpoch,
            'cards': <Map<String, Object?>>[
              for (final FlashcardModel card
                  in cardsByDeck[deck.id] ?? const <FlashcardModel>[])
                <String, Object?>{
                  'front': card.front,
                  'back': card.back,
                  'tag': card.tag,
                  'sourcePage': card.sourcePage,
                  'fsrsJson': card.fsrsJson,
                  'dueAt': card.dueAt.millisecondsSinceEpoch,
                },
            ],
          },
      ],
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Writes a timestamped backup file and opens the Android share sheet.
  ///
  /// Returns the number of decks included in the shared file.
  Future<int> shareExport() async {
    final String json = await buildJson();
    final Directory temp = await getTemporaryDirectory();
    final String stamp = _timestampForFile(DateTime.now());
    final File file = File(p.join(temp.path, 'folio-backup-$stamp.json'));
    await file.writeAsString(json, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path, mimeType: 'application/json')],
        subject: 'Folio backup · $stamp',
        title: 'Share Folio backup',
      ),
    );
    final int decks = _countDecks(json);
    return decks;
  }

  static int _countDecks(String json) {
    final Object? decoded = jsonDecode(json);
    if (decoded is Map<String, Object?>) {
      final Object? decks = decoded['decks'];
      if (decks is List<Object?>) {
        return decks.length;
      }
    }
    return 0;
  }

  /// Lets the user pick a `.json` backup and restores every deck inside it.
  ///
  /// Returns null when the picker is dismissed.
  Future<BackupImportResult?> importFromPicker() async {
    final PlatformFile? file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: <String>['json'],
      dialogTitle: 'Pick a Folio backup',
    );
    if (file == null) {
      return null;
    }
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      throw const BackupFormatException('The selected file could not be read.');
    }
    final String json = utf8.decode(bytes, allowMalformed: true);
    return importJson(json);
  }

  /// Restores decks from [json]; public so backups can be pasted in tests.
  Future<BackupImportResult> importJson(String json) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const BackupFormatException(
        'This file is not valid JSON. Pick a Folio backup exported from '
        'Settings.',
      );
    }

    final List<Object?> deckEntries;
    if (decoded is List<Object?>) {
      deckEntries = decoded;
    } else if (decoded is Map<String, Object?> &&
        decoded['decks'] is List<Object?>) {
      deckEntries = decoded['decks']! as List<Object?>;
    } else {
      throw const BackupFormatException(
        'No decks were found in this JSON file. Pick a Folio deck backup.',
      );
    }

    if (deckEntries.isEmpty) {
      throw const BackupFormatException('This backup contains no decks.');
    }

    final DatabaseHelper database = DatabaseHelper.instance;
    int deckCount = 0;
    int cardCount = 0;

    for (final Object? entry in deckEntries) {
      if (entry is! Map<String, Object?>) {
        continue;
      }
      final String title = _asText(entry['title'], fallback: 'Restored deck');
      final String source = _asText(
        entry['sourceFilename'],
        fallback: 'JSON backup',
      );
      final int createdAt =
          _asInt(entry['createdAt']) ?? DateTime.now().millisecondsSinceEpoch;

      final int deckId = await database.insertDeck(
        DeckModel(
          title: title,
          sourceFilename: source,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
        ),
      );
      deckCount++;

      final Object? rawCards = entry['cards'];
      if (rawCards is! List<Object?>) {
        continue;
      }

      final List<FlashcardModel> cards = <FlashcardModel>[];
      for (final Object? rawCard in rawCards) {
        if (rawCard is! Map<String, Object?>) {
          continue;
        }
        final String front = _asText(rawCard['front'], fallback: '');
        final String back = _asText(rawCard['back'], fallback: '');
        if (front.isEmpty || back.isEmpty) {
          continue;
        }
        final String? tag = _asTextOrNull(rawCard['tag']);
        final int? page = _asInt(rawCard['sourcePage']);
        final int dueAt =
            _asInt(rawCard['dueAt']) ?? DateTime.now().millisecondsSinceEpoch;
        cards.add(
          FlashcardModel(
            deckId: deckId,
            front: front,
            back: back,
            tag: tag,
            sourcePage: page,
            fsrsJson: _asFsrsJson(rawCard['fsrsJson']),
            dueAt: DateTime.fromMillisecondsSinceEpoch(dueAt),
          ),
        );
      }

      if (cards.isNotEmpty) {
        await database.insertCards(cards);
        cardCount += cards.length;
      }
    }

    if (deckCount == 0) {
      throw const BackupFormatException(
        'This backup did not contain any readable decks.',
      );
    }
    return BackupImportResult(decks: deckCount, cards: cardCount);
  }

  static String _timestampForFile(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}${two(value.month)}${two(value.day)}-'
        '${two(value.hour)}${two(value.minute)}${two(value.second)}';
  }

  static String _asText(Object? value, {required String fallback}) {
    if (value is String && value.trim().isNotEmpty) {
      return value;
    }
    return fallback;
  }

  static String? _asTextOrNull(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return value;
    }
    return null;
  }

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  static String? _asFsrsJson(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value.isEmpty ? null : value;
    }
    if (value is Map<String, Object?> || value is List<Object?>) {
      return jsonEncode(value);
    }
    return null;
  }
}
