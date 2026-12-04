/// Curated on-device GGUF models and their download lifecycle.
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A GGUF model that can run locally through `llamadart`.
class LocalModelInfo {
  const LocalModelInfo({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.downloadUrl,
    required this.sizeLabel,
    required this.approxBytes,
    required this.description,
    required this.appendNoThink,
  });

  /// Stable identifier used for persistence and selection.
  final String id;

  /// Short human-readable name shown in the UI.
  final String displayName;

  /// File name stored inside `<app support>/models/`.
  final String fileName;

  /// Hugging Face (or compatible) direct download URL.
  final String downloadUrl;

  /// Approximate download size, e.g. `1.2 GB`.
  final String sizeLabel;

  /// Approximate size in bytes, useful for progress fallbacks.
  final int approxBytes;

  /// One-line explanation of the model's strengths.
  final String description;

  /// Whether prompts should end with `/no_think` (Qwen3 family).
  final bool appendNoThink;

  /// The curated models that fit a 6 GB Android phone.
  static const List<LocalModelInfo> curated = <LocalModelInfo>[
    LocalModelInfo(
      id: 'qwen3-1.7b-q4km',
      displayName: 'Qwen3 1.7B',
      fileName: 'Qwen3-1.7B-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf',
      sizeLabel: '1.2 GB',
      approxBytes: 1_200_000_000,
      description:
          'Best JSON reliability of the two. Uses /no_think to skip long '
          'reasoning traces and save RAM.',
      appendNoThink: true,
    ),
    LocalModelInfo(
      id: 'gemma-3-1b-it-q4km',
      displayName: 'Gemma 3 1B',
      fileName: 'gemma-3-1b-it-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf',
      sizeLabel: '0.9 GB',
      approxBytes: 900_000_000,
      description:
          'Smallest download and lowest RAM footprint. Concise answers, '
          'simpler JSON, no thinking mode.',
      appendNoThink: false,
    ),
  ];

  /// Looks up a curated model by [id]; returns `null` when unknown.
  static LocalModelInfo? byId(String id) {
    for (final LocalModelInfo model in curated) {
      if (model.id == id) {
        return model;
      }
    }
    return null;
  }
}

/// Progress callback for model downloads: received and total bytes.
typedef LocalModelProgressCallback = void Function(int received, int total);

/// A download failure with a user-readable reason (HTTP status or network).
class LocalModelDownloadException implements Exception {
  const LocalModelDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Downloads and deletes GGUF files in the app support directory.
class LocalModelManager {
  LocalModelManager({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  Future<Directory> _modelsDirectory() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory models = Directory(p.join(support.path, 'models'));
    if (!await models.exists()) {
      await models.create(recursive: true);
    }
    return models;
  }

  /// Absolute path where [model] is stored.
  Future<String> pathFor(LocalModelInfo model) async {
    final Directory directory = await _modelsDirectory();
    return p.join(directory.path, model.fileName);
  }

  /// Whether [model] exists on disk with a non-empty file.
  Future<bool> isDownloaded(LocalModelInfo model) async {
    return (await downloadedBytes(model)) > 0;
  }

  /// Bytes currently stored for [model], or `0` when not downloaded.
  Future<int> downloadedBytes(LocalModelInfo model) async {
    final File file = File(await pathFor(model));
    if (!await file.exists()) {
      return 0;
    }
    return file.length();
  }

  /// Downloads [model] into the models directory.
  ///
  /// The transfer writes to a `.part` file and only renames it once complete.
  /// [cancelToken] aborts the download; [onProgress] receives byte counts.
  Future<void> download(
    LocalModelInfo model, {
    CancelToken? cancelToken,
    LocalModelProgressCallback? onProgress,
  }) async {
    final String targetPath = await pathFor(model);
    final String partialPath = '$targetPath.part';
    final File partialFile = File(partialPath);

    if (await partialFile.exists()) {
      await partialFile.delete();
    }

    try {
      await _dio.download(
        model.downloadUrl,
        partialPath,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        options: Options(
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(minutes: 15),
        ),
      );

      final File targetFile = File(targetPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await partialFile.rename(targetPath);
    } catch (error) {
      if (await partialFile.exists()) {
        try {
          await partialFile.delete();
        } catch (_) {
          // Best-effort cleanup; the original error is surfaced below.
        }
      }
      // Cancellation keeps its DioException so callers can recognise it.
      if (error is DioException && CancelToken.isCancel(error)) {
        rethrow;
      }
      if (error is DioException) {
        throw LocalModelDownloadException(_describeDownloadError(error, model));
      }
      if (error is SocketException) {
        throw LocalModelDownloadException(
          'Network error while downloading ${model.displayName}: '
          '${error.osError?.message ?? error.message}.',
        );
      }
      throw LocalModelDownloadException(
        'Download of ${model.displayName} failed: $error',
      );
    }
  }

  static String _describeDownloadError(
    DioException error,
    LocalModelInfo model,
  ) {
    final Uri uri = error.requestOptions.uri;
    final String host = uri.host.isEmpty ? uri.toString() : uri.host;
    final int? status = error.response?.statusCode;

    if (status != null) {
      final String reason = (error.response?.statusMessage ?? '').trim();
      final String suffix = reason.isEmpty ? '' : ' $reason';
      final String hint = switch (status) {
        401 ||
        403 => ' The file is gated or its URL moved — update the model source.',
        404 => ' The file was not found at this URL.',
        >= 500 => ' The server is unavailable; try again shortly.',
        _ => '',
      };
      return 'HTTP $status$suffix while downloading '
          '${model.displayName} from $host.$hint';
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return 'Connection timeout while contacting $host. Check your '
            'internet connection and try again.';
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'Download timed out from $host. Try again on a stable '
            'Wi-Fi connection.';
      case DioExceptionType.badCertificate:
        return 'Secure connection to $host failed (TLS certificate '
            'rejected).';
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        final Object? inner = error.error;
        if (inner is SocketException) {
          final String socketReason = inner.osError?.message ?? inner.message;
          if (socketReason.toLowerCase().contains('failed host lookup') ||
              socketReason.toLowerCase().contains('nodename nor servname')) {
            return 'No internet permission/DNS lookup failed for $host '
                '($socketReason).';
          }
          return 'Network error ($socketReason) while contacting $host.';
        }
        return 'Network error while contacting $host: '
            '${error.message ?? 'no connection'}.';
      case DioExceptionType.badResponse:
        return 'Unexpected response from $host: '
            '${error.message ?? 'no response body'}.';
      case DioExceptionType.cancel:
        return 'Download of ${model.displayName} was canceled.';
    }
  }

  /// Deletes [model] and any leftover partial download.
  Future<void> delete(LocalModelInfo model) async {
    final String targetPath = await pathFor(model);
    for (final String candidate in <String>[targetPath, '$targetPath.part']) {
      final File file = File(candidate);
      if (await file.exists()) {
        await file.delete();
      }
    }
  }
}

/// Provides the [LocalModelManager] used by the on-device generation flow.
final Provider<LocalModelManager> localModelManagerProvider =
    Provider<LocalModelManager>((ref) => LocalModelManager());

/// Holds the currently selected local model.
class SelectedLocalModelNotifier extends Notifier<LocalModelInfo> {
  @override
  LocalModelInfo build() => LocalModelInfo.curated.first;

  /// Selects [model] for the next generation run.
  void select(LocalModelInfo model) {
    state = model;
  }

  /// Selects a curated model by [id], ignoring unknown ids.
  void selectById(String id) {
    final LocalModelInfo? model = LocalModelInfo.byId(id);
    if (model != null) {
      state = model;
    }
  }
}

/// The user's chosen local GGUF model.
final NotifierProvider<SelectedLocalModelNotifier, LocalModelInfo>
selectedLocalModelProvider =
    NotifierProvider<SelectedLocalModelNotifier, LocalModelInfo>(
      SelectedLocalModelNotifier.new,
    );
