/// Live Android system-notification progress for GGUF model downloads.
///
/// Backed by a lightweight `folio/download_notification` [MethodChannel] in
/// `MainActivity`. Updates are throttled because Android SystemUI drops
/// notifications that are re-posted more often than roughly once every
/// 500 ms. Non-Android hosts silently ignore every call.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges model download progress to an ongoing Android notification.
abstract final class DownloadNotificationService {
  static const MethodChannel _channel = MethodChannel(
    'folio/download_notification',
  );

  /// Minimum gap between two progress posts for the same notification.
  static const Duration _minUpdateInterval = Duration(milliseconds: 500);

  static int? _lastId;
  static int? _lastProgress;
  static bool _lastIndeterminate = false;
  static DateTime? _lastUpdateAt;

  /// Whether notifications can be posted on this host.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Shows or updates an ongoing progress notification.
  ///
  /// [progress] and [max] describe the bar; pass `indeterminate: true` while
  /// the transfer is still negotiating. Updates for the same [id] are
  /// throttled to at most one every 500 ms.
  static Future<void> showProgress({
    required int id,
    required String title,
    required String body,
    required int progress,
    required int max,
    bool indeterminate = false,
  }) async {
    if (!isSupported) {
      return;
    }

    final DateTime now = DateTime.now();
    final bool sameNotification = _lastId == id;
    if (sameNotification &&
        !indeterminate &&
        _lastProgress == progress &&
        _lastIndeterminate == indeterminate) {
      return;
    }
    if (sameNotification &&
        !indeterminate &&
        _lastUpdateAt != null &&
        now.difference(_lastUpdateAt!) < _minUpdateInterval) {
      return;
    }

    _lastId = id;
    _lastProgress = progress;
    _lastIndeterminate = indeterminate;
    _lastUpdateAt = now;

    await _invoke('showProgress', <String, dynamic>{
      'id': id,
      'title': title,
      'body': body,
      'progress': progress,
      'max': max,
      'indeterminate': indeterminate,
    });
  }

  /// Replaces the ongoing notification with a final completion, paused or
  /// error notification.
  static Future<void> complete({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!isSupported) {
      return;
    }
    _resetThrottle(id);
    await _invoke('complete', <String, dynamic>{
      'id': id,
      'title': title,
      'body': body,
    });
  }

  /// Cancels notification [id] entirely.
  static Future<void> cancel(int id) async {
    if (!isSupported) {
      return;
    }
    _resetThrottle(id);
    await _invoke('cancel', <String, dynamic>{'id': id});
  }

  static void _resetThrottle(int id) {
    if (_lastId == id) {
      _lastId = null;
      _lastProgress = null;
      _lastIndeterminate = false;
      _lastUpdateAt = null;
    }
  }

  static Future<void> _invoke(
    String method,
    Map<String, dynamic> arguments,
  ) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Hosts without the native handler simply skip notifications.
    } on PlatformException {
      // Notifications are best-effort; the download continues regardless.
    }
  }
}
