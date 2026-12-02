/// PDF extraction and chunking for Folio's import pipeline.
///
/// Uses `file_picker` to choose a `.pdf` and `syncfusion_flutter_pdf` to read
/// total page count and per-page text. Detects scanned/image-only PDFs and
/// splits pages into 650-word chunks with an 80-word overlap, tracking each
/// chunk's starting `source_page`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Threshold below which a PDF is treated as scanned / image-only.
const int _scannedCharsPerPageThreshold = 25;

/// Words per AI-generation chunk.
const int _wordsPerChunk = 650;

/// Overlapping words between consecutive chunks.
const int _chunkOverlap = 80;

/// A picked PDF ready for extraction.
class PdfFileInfo {
  const PdfFileInfo({
    required this.path,
    required this.name,
    required this.sizeBytes,
  });

  final String path;
  final String name;
  final int sizeBytes;

  String get sizeLabel {
    final double kb = sizeBytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(0)} KB';
    }
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }
}

/// One extracted page of text.
class PdfPageText {
  const PdfPageText({
    required this.pageNumber,
    required this.text,
  });

  /// 1-indexed page number.
  final int pageNumber;
  final String text;
}

/// Result of extracting every page of a PDF.
class PdfExtractionResult {
  const PdfExtractionResult({
    required this.fileInfo,
    required this.totalPages,
    required this.pages,
  });

  final PdfFileInfo fileInfo;
  final int totalPages;
  final List<PdfPageText> pages;

  /// Average characters extracted per page. Used for scanned detection.
  double get averageCharsPerPage {
    if (pages.isEmpty) {
      return 0;
    }
    final int total = pages.fold<int>(
      0,
      (int sum, PdfPageText page) => sum + page.text.length,
    );
    return total / pages.length;
  }

  /// Whether this looks like a scanned/image-only PDF.
  bool get isLikelyScanned =>
      averageCharsPerPage < _scannedCharsPerPageThreshold;
}

/// One generation chunk: 650 words (+ 80-word overlap) with start page.
class PdfChunk {
  const PdfChunk({
    required this.text,
    required this.startPage,
    required this.wordCount,
  });

  final String text;
  final int startPage;
  final int wordCount;
}

/// Thrown when a PDF cannot be parsed or is scanned/image-only.
class PdfExtractionException implements Exception {
  const PdfExtractionException(this.message);
  final String message;
  @override
  String toString() => 'PdfExtractionException: $message';
}

/// Service that picks, parses, and chunks PDFs for flashcard generation.
class PdfExtractorService {
  PdfExtractorService();

  /// Lets the user pick a single `.pdf` via the system file picker.
  /// Returns `null` if the user cancelled.
  Future<PdfFileInfo?> pickPdf() async {
    final PlatformFile? file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: <String>['pdf'],
    );
    if (file == null) {
      return null;
    }
    final String? path = file.path;
    if (path == null) {
      return null;
    }
    final int sizeBytes = file.lengthSync() ?? await file.length() ?? 0;
    return PdfFileInfo(
      path: path,
      name: p.basename(path),
      sizeBytes: sizeBytes,
    );
  }

  /// Extracts every page's text from [fileInfo]. Throws
  /// [PdfExtractionException] on parse failure.
  Future<PdfExtractionResult> extract(PdfFileInfo fileInfo) async {
    final Uint8List bytes;
    try {
      bytes = await File(fileInfo.path).readAsBytes();
    } catch (error) {
      throw PdfExtractionException('Could not read "${fileInfo.name}".');
    }

    late final PdfDocument document;
    try {
      document = PdfDocument(inputBytes: bytes);
    } catch (error) {
      throw PdfExtractionException(
        '"${fileInfo.name}" is not a valid PDF file.',
      );
    }

    try {
      final int totalPages = document.pages.count;
      final PdfTextExtractor extractor = PdfTextExtractor(document);
      final List<PdfPageText> pages = <PdfPageText>[];
      for (int index = 0; index < totalPages; index++) {
        final String pageText = extractor.extractText(
          startPageIndex: index,
          endPageIndex: index,
        );
        pages.add(PdfPageText(pageNumber: index + 1, text: pageText));
      }
      return PdfExtractionResult(
        fileInfo: fileInfo,
        totalPages: totalPages,
        pages: pages,
      );
    } finally {
      document.dispose();
    }
  }

  /// Splits [pages] into 650-word chunks with an 80-word overlap, tagging each
  /// chunk with the 1-indexed page its first word came from.
  List<PdfChunk> chunkPages(List<PdfPageText> pages) {
    if (pages.isEmpty) {
      return <PdfChunk>[];
    }

    // Flatten every word tagged with the page it appeared on.
    final List<({String word, int page})> tagged =
        <({String word, int page})>[];
    for (final PdfPageText page in pages) {
      final List<String> words = page.text.split(RegExp(r'\s+'));
      for (final String word in words) {
        if (word.isNotEmpty) {
          tagged.add((word: word, page: page.pageNumber));
        }
      }
    }

    final List<PdfChunk> chunks = <PdfChunk>[];
    int cursor = 0;
    while (cursor < tagged.length) {
      final int end = (cursor + _wordsPerChunk).clamp(0, tagged.length);
      final List<({String word, int page})> slice =
          tagged.sublist(cursor, end);
      final String text = slice.map((dynamic w) => w.word).join(' ');
      chunks.add(
        PdfChunk(
          text: text,
          startPage: slice.first.page,
          wordCount: slice.length,
        ),
      );
      if (end >= tagged.length) {
        break;
      }
      cursor = (end - _chunkOverlap).clamp(0, end - 1);
    }
    return chunks;
  }
}
