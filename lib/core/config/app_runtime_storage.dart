import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Centralized OS-level runtime storage resolver for ThreadStock caches and
/// durable local state.
///
/// Guarantees runtime caches are never written inside the repository's
/// `config/` workspace directory:
/// - Under `flutter test` (`FLUTTER_TEST=true`): resolves to an isolated
///   per-isolate directory under [Directory.systemTemp].
/// - On Windows: resolves to `%LOCALAPPDATA%\ThreadStock` (falling back to
///   `%APPDATA%\ThreadStock` or system temp).
/// - On macOS / Linux: resolves to `$XDG_CACHE_HOME/ThreadStock` or
///   `$HOME/.local/share/ThreadStock` (falling back to system temp).
abstract final class AppRuntimeStorage {
  @visibleForTesting
  static String? customDirectoryPathForTesting;

  static Directory? _flutterTestIsolatedDir;

  /// Resolves and ensures the OS-appropriate ThreadStock runtime directory.
  static Directory? resolveDirectory() {
    try {
      if (customDirectoryPathForTesting != null) {
        final dir = Directory(customDirectoryPathForTesting!);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        return dir;
      }

      if (Platform.environment['FLUTTER_TEST'] == 'true') {
        _flutterTestIsolatedDir ??= Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}'
          'ts_flutter_test_runtime_${pid}_${Isolate.current.hashCode}',
        );
        if (!_flutterTestIsolatedDir!.existsSync()) {
          _flutterTestIsolatedDir!.createSync(recursive: true);
        }
        return _flutterTestIsolatedDir;
      }

      if (Platform.isWindows) {
        final base =
            Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'];
        if (base != null && base.trim().isNotEmpty) {
          final dir = Directory('$base\\ThreadStock');
          if (!dir.existsSync()) dir.createSync(recursive: true);
          return dir;
        }
      } else {
        final xdgCache = Platform.environment['XDG_CACHE_HOME'];
        if (xdgCache != null && xdgCache.trim().isNotEmpty) {
          final dir = Directory('$xdgCache/ThreadStock');
          if (!dir.existsSync()) dir.createSync(recursive: true);
          return dir;
        }
        final home = Platform.environment['HOME'];
        if (home != null && home.trim().isNotEmpty) {
          final dir = Directory('$home/.local/share/ThreadStock');
          if (!dir.existsSync()) dir.createSync(recursive: true);
          return dir;
        }
      }

      final fallback = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}ThreadStock',
      );
      if (!fallback.existsSync()) fallback.createSync(recursive: true);
      return fallback;
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'AppRuntimeStorage',
        'Failed to resolve runtime storage directory',
        error,
        stackTrace,
      );
      return null;
    }
  }

  /// Resolves a runtime file named [fileName] inside the OS app storage dir.
  ///
  /// When [migrateLegacyConfigFile] is true (and not running under
  /// `FLUTTER_TEST`), copies any pre-existing legacy `config/<fileName>` file
  /// once into the OS directory so desktop users retain local state.
  static File? resolveFile(
    String fileName, {
    bool migrateLegacyConfigFile = true,
  }) {
    final dir = resolveDirectory();
    if (dir == null) return null;
    final target = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (migrateLegacyConfigFile &&
        Platform.environment['FLUTTER_TEST'] != 'true' &&
        !target.existsSync()) {
      try {
        final legacy = File('config${Platform.pathSeparator}$fileName');
        if (legacy.existsSync()) {
          target.writeAsStringSync(legacy.readAsStringSync(), flush: true);
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed(
          'AppRuntimeStorage',
          'Best-effort migration of legacy config/$fileName skipped',
          error,
          stackTrace,
        );
      }
    }
    return target;
  }

  /// Sanitizes an arbitrary identifier for safe filename interpolation.
  static String sanitizeFilenameSegment(String raw) =>
      raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}
