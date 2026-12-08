/// Keeps the Android screen awake while long on-device generation runs.
///
/// Backed by a tiny `folio/keep_screen_on` [MethodChannel] in `MainActivity`
/// that toggles `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`. No extra
/// plugin dependency is required.
library;

import 'package:flutter/services.dart';

abstract final class ScreenKeepAwake {
  static const MethodChannel _channel = MethodChannel('folio/keep_screen_on');

  /// Enables or disables the keep-awake flag in one call.
  static Future<void> setEnabled(bool enabled) => _set(enabled);

  static Future<void> enable() => _set(true);

  static Future<void> disable() => _set(false);

  static Future<void> _set(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      // Non-Android hosts simply keep their default behaviour.
    } on PlatformException {
      // The flag is a best-effort optimisation; generation still proceeds.
    }
  }
}
