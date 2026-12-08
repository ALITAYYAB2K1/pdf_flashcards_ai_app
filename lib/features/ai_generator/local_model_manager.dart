/// Curated on-device GGUF models and their download lifecycle.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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

  /// Automatic retries for transient socket/timeout drops.
  static const int _maxRetries = 3;

  /// Minimum gap between progress callbacks while streaming.
  static const int _progressIntervalMs = 120;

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

  /// Bytes saved in the `<targetPath>.part` file, or `0` when there is none.
  ///
  /// A non-zero value means an interrupted or paused download can be resumed
  /// from that exact byte offset.
  Future<int> partialBytes(LocalModelInfo model) async {
    final String targetPath = await pathFor(model);
    return _lengthOf(File('$targetPath.part'));
  }

  /// Downloads [model] into the models directory, resuming any `.part` file.
  ///
  /// The transfer writes to `<target>.part` and only renames it once complete.
  /// Interrupted transfers keep the `.part` file so a later call can request
  /// `Range: bytes=<saved>-` and continue from the exact byte offset. Transient
  /// socket or timeout drops are retried automatically (up to [_maxRetries])
  /// before a [LocalModelDownloadException] is surfaced.
  ///
  /// [cancelToken] pauses the transfer without deleting the partial file;
  /// [onProgress] receives cumulative byte counts.
  Future<void> download(
    LocalModelInfo model, {
    CancelToken? cancelToken,
    LocalModelProgressCallback? onProgress,
  }) async {
    final String targetPath = await pathFor(model);
    final File partialFile = File('$targetPath.part');
    final File targetFile = File(targetPath);

    int retries = 0;
    bool rangeResetTried = false;

    while (true) {
      _throwIfCancelled(cancelToken, model);
      try {
        final bool restartFromZero = await _streamOnce(
          model,
          partialFile: partialFile,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
        if (restartFromZero) {
          if (rangeResetTried) {
            throw LocalModelDownloadException(
              'The server refused to resume ${model.displayName}. '
              'Tap Download again to start over.',
            );
          }
          rangeResetTried = true;
          continue;
        }
        await _promotePartial(partialFile, targetFile);
        final int completedBytes = await targetFile.length();
        onProgress?.call(completedBytes, completedBytes);
        return;
      } catch (error) {
        if (error is LocalModelDownloadException) {
          rethrow;
        }
        if (error is DioException && CancelToken.isCancel(error)) {
          rethrow;
        }
        if (!_isTransient(error) || retries >= _maxRetries) {
          throw LocalModelDownloadException(_describeFailure(error, model));
        }
        retries += 1;
        await Future<void>.delayed(Duration(milliseconds: 400 * retries));
      }
    }
  }

  /// Performs one HTTP request and streams its body into [partialFile].
  ///
  /// Returns `true` when the saved bytes were rejected by the server and the
  /// caller should retry once from byte 0.
  Future<bool> _streamOnce(
    LocalModelInfo model, {
    required File partialFile,
    required CancelToken? cancelToken,
    required LocalModelProgressCallback? onProgress,
  }) async {
    final int existingBytes = await _lengthOf(partialFile);
    final Response<ResponseBody> response = await _dio.get<ResponseBody>(
      model.downloadUrl,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(minutes: 15),
        headers: existingBytes > 0
            ? <String, dynamic>{'Range': 'bytes=$existingBytes-'}
            : null,
        validateStatus: (int? status) =>
            status != null && (status < 400 || status == 416),
        followRedirects: true,
        maxRedirects: 5,
      ),
    );

    final ResponseBody? body = response.data;
    if (body == null) {
      throw LocalModelDownloadException(
        'The server returned an empty response for ${model.displayName}.',
      );
    }

    final int status = response.statusCode ?? 0;
    final String? contentRange = response.headers.value('content-range');

    if (status == 416) {
      await _drain(body);
      // RFC 7233 servers report the real file size as `bytes */<total>`.
      final int? remoteTotal = _totalFromContentRange(contentRange);
      final bool complete =
          existingBytes > 0 &&
          (remoteTotal != null
              ? existingBytes >= remoteTotal
              : existingBytes >= model.approxBytes);
      if (complete) {
        return false;
      }
      // The saved bytes are unusable; start over exactly once.
      if (await partialFile.exists()) {
        await partialFile.delete();
      }
      return true;
    }

    if (status != 200 && status != 206) {
      await _drain(body);
      throw LocalModelDownloadException(
        'HTTP $status while downloading ${model.displayName}.',
      );
    }

    if (status == 206) {
      final int? rangeStart = _rangeStart(contentRange);
      if (rangeStart != null && rangeStart != existingBytes) {
        // The server resumed from a different offset than requested.
        await _drain(body);
        if (await partialFile.exists()) {
          await partialFile.delete();
        }
        return true;
      }
    }

    final int contentLength = body.contentLength;
    final int startOffset = status == 206 ? existingBytes : 0;
    final int? exactTotal = status == 206
        ? (_totalFromContentRange(contentRange) ??
              (contentLength > 0 ? existingBytes + contentLength : null))
        : (contentLength > 0 ? contentLength : null);
    final int totalBytes = exactTotal ?? model.approxBytes;

    final IOSink sink = partialFile.openWrite(
      mode: status == 206 ? FileMode.append : FileMode.write,
    );
    await _pumpBody(
      body.stream,
      sink: sink,
      startOffset: startOffset,
      totalBytes: totalBytes,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );

    if (exactTotal != null) {
      final int writtenBytes = await _lengthOf(partialFile);
      if (writtenBytes < exactTotal) {
        // The socket closed before the advertised length arrived; retry with a
        // Range request from the bytes that actually reached the disk.
        throw DioException.connectionError(
          requestOptions: response.requestOptions,
          reason: 'Connection closed after $writtenBytes of $exactTotal bytes.',
        );
      }
    }
    return false;
  }

  /// Writes [stream] into [sink], reporting throttled cumulative progress.
  Future<void> _pumpBody(
    Stream<Uint8List> stream, {
    required IOSink sink,
    required int startOffset,
    required int totalBytes,
    required CancelToken? cancelToken,
    required LocalModelProgressCallback? onProgress,
  }) async {
    int sessionBytes = 0;
    final Stopwatch sinceReport = Stopwatch()..start();
    onProgress?.call(startOffset, totalBytes);
    // `IOSink.addStream` applies backpressure, so 1 GB+ bodies never buffer
    // in memory. Throwing here cancels the response subscription as well.
    final Stream<Uint8List> tracked = stream.map((Uint8List chunk) {
      if (cancelToken != null && cancelToken.isCancelled) {
        throw cancelToken.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: ''),
              reason: 'Download paused',
            );
      }
      sessionBytes += chunk.length;
      if (sinceReport.elapsedMilliseconds >= _progressIntervalMs) {
        sinceReport.reset();
        onProgress?.call(startOffset + sessionBytes, totalBytes);
      }
      return chunk;
    });
    bool streamFailed = true;
    try {
      await sink.addStream(tracked);
      streamFailed = false;
      onProgress?.call(startOffset + sessionBytes, totalBytes);
    } finally {
      try {
        await sink.flush();
      } finally {
        if (streamFailed) {
          // On a stream error the file consumer has already closed the file;
          // close again best-effort so the original error is not masked.
          try {
            await sink.close();
          } catch (_) {
            // Already closed by the consumer.
          }
        } else {
          await sink.close();
        }
      }
    }
  }

  /// Resolves the saved byte count of [file], or `0` when it does not exist.
  static Future<int> _lengthOf(File file) async {
    if (!await file.exists()) {
      return 0;
    }
    return file.length();
  }

  /// Replaces [target] with a fully downloaded [partial] file.
  static Future<void> _promotePartial(File partial, File target) async {
    if (await target.exists()) {
      await target.delete();
    }
    await partial.rename(target.path);
  }

  /// Discards a response body that will not be written to disk.
  static Future<void> _drain(ResponseBody body) async {
    try {
      await body.stream.drain<void>();
    } catch (_) {
      // The body is irrelevant; ignore transport errors while discarding it.
    }
  }

  /// Reads the total size from a `Content-Range: bytes a-b/total` header.
  static int? _totalFromContentRange(String? header) {
    if (header == null) {
      return null;
    }
    final int slash = header.lastIndexOf('/');
    if (slash < 0 || slash == header.length - 1) {
      return null;
    }
    final String total = header.substring(slash + 1).trim();
    if (total == '*') {
      return null;
    }
    return int.tryParse(total);
  }

  /// Reads the first byte offset from a `Content-Range: bytes a-b/total` header.
  static int? _rangeStart(String? header) {
    if (header == null) {
      return null;
    }
    final String value = header.trim();
    if (!value.startsWith('bytes ')) {
      return null;
    }
    final int dash = value.indexOf('-');
    if (dash <= 6) {
      return null;
    }
    return int.tryParse(value.substring(6, dash).trim());
  }

  /// Throws the cancellation error when the user paused the download.
  static void _throwIfCancelled(
    CancelToken? cancelToken,
    LocalModelInfo model,
  ) {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw cancelToken.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: model.downloadUrl),
            reason: 'Download paused',
          );
    }
  }

  /// Whether [error] is a temporary network problem worth retrying.
  static bool _isTransient(Object error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.transformTimeout:
        case DioExceptionType.connectionError:
        case DioExceptionType.unknown:
          return true;
        case DioExceptionType.badResponse:
          final int? status = error.response?.statusCode;
          return status != null && status >= 500;
        case DioExceptionType.badCertificate:
        case DioExceptionType.cancel:
          return false;
      }
    }
    return error is SocketException ||
        error is TimeoutException ||
        error is HttpException;
  }

  static String _describeFailure(Object error, LocalModelInfo model) {
    if (error is DioException) {
      return _describeDownloadError(error, model);
    }
    if (error is SocketException) {
      return 'Network error while downloading ${model.displayName}: '
          '${error.osError?.message ?? error.message}.';
    }
    if (error is TimeoutException) {
      return 'Download of ${model.displayName} timed out. Tap Resume to '
          'continue from the saved bytes.';
    }
    if (error is HttpException) {
      return 'The connection to the model host was interrupted while '
          'downloading ${model.displayName}. Tap Resume to continue.';
    }
    return 'Download of ${model.displayName} failed: $error';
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
