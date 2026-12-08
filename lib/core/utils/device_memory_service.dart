/// Live device memory statistics and on-device engine footprint estimates.
///
/// Backed by the `folio/memory_info` [MethodChannel] in `MainActivity`, which
/// reports Android `ActivityManager.MemoryInfo` totals plus this process's
/// resident set size from `/proc/self/status`. Non-Android hosts simply return
/// no stats so the UI can stay quiet.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A single snapshot of system memory and this app's resident footprint.
class DeviceMemoryStats {
  const DeviceMemoryStats({
    required this.totalRamBytes,
    required this.availRamBytes,
    required this.lowMemory,
    required this.appRssBytes,
  });

  /// Physical RAM reported by the OS.
  final int totalRamBytes;

  /// Memory currently available to new processes.
  final int availRamBytes;

  /// Whether Android currently considers system memory low.
  final bool lowMemory;

  /// Resident set size of this app process.
  final int appRssBytes;

  /// Total RAM currently in use across the whole device.
  int get usedRamBytes {
    final int used = totalRamBytes - availRamBytes;
    return used < 0 ? 0 : used;
  }
}

/// MB/GB formatting shared by the memory dialog and settings cards.
abstract final class MemoryFormat {
  static const int _bytesPerMb = 1024 * 1024;
  static const int _bytesPerGb = 1024 * 1024 * 1024;

  /// Formats [bytes] as whole megabytes, e.g. `184 MB`.
  static String megabytes(int bytes) {
    final double value = bytes / _bytesPerMb;
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} MB';
  }

  /// Formats [bytes] as gigabytes, e.g. `5.8 GB`.
  static String gigabytes(int bytes, {int decimals = 1}) {
    return '${(bytes / _bytesPerGb).toStringAsFixed(decimals)} GB';
  }

  /// Picks GB above 1 GiB and MB below it.
  static String auto(int bytes) {
    if (bytes >= _bytesPerGb) {
      return gigabytes(bytes, decimals: bytes >= 10 * _bytesPerGb ? 0 : 1);
    }
    return megabytes(bytes);
  }
}

/// Estimated peak RAM used by the selected AI engine while generating.
abstract final class EngineMemoryFootprint {
  /// Qwen3 1.7B Q4_K_M plus its 2048-token context.
  static const String qwen3_1_7b = '~1.3 GB';

  /// Gemma 3 1B Q4_K_M plus its 2048-token context.
  static const String gemma3_1b = '~1.0 GB';

  /// Cloud/BYOK engines keep no GGUF model in RAM.
  static const String cloud = '~0 MB model RAM';

  /// Maps a curated model display name to its peak-RAM estimate.
  static String forLocalModel(String displayName) {
    final String normalized = displayName.toLowerCase();
    if (normalized.contains('qwen')) {
      return qwen3_1_7b;
    }
    if (normalized.contains('gemma')) {
      return gemma3_1b;
    }
    return '~1.0–1.3 GB';
  }
}

/// Reads memory statistics from the Android host.
class DeviceMemoryService {
  const DeviceMemoryService();

  static const MethodChannel _channel = MethodChannel('folio/memory_info');

  /// Free RAM below this is too tight to load a 1B+ GGUF model safely.
  static const int lowFreeRamThresholdBytes = 1536 * 1024 * 1024;

  /// Whether the native memory channel is available on this host.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns the latest snapshot, or `null` when the host cannot provide one.
  Future<DeviceMemoryStats?> read() async {
    if (!isSupported) {
      return null;
    }
    try {
      final Map<String, Object?>? raw = await _channel
          .invokeMapMethod<String, Object?>('getMemoryStats');
      if (raw == null) {
        return null;
      }
      return DeviceMemoryStats(
        totalRamBytes: (raw['totalRamBytes'] as num?)?.toInt() ?? 0,
        availRamBytes: (raw['availRamBytes'] as num?)?.toInt() ?? 0,
        lowMemory: raw['lowMemory'] == true,
        appRssBytes: (raw['appRssBytes'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
