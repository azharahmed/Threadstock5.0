import 'dart:io';
import 'dart:isolate';

import 'package:threadstock/core/logging/app_logger.dart';

/// Centralized OS-level runtime storage resolver for ThreadStock caches and
/// durable local state.
///
/// Guarantees runtime caches are never written inside the repository's
/// `config/` workspace directory:
/// - Under `flutter test` (`FLUTTER_TEST=true`): resolves to an isolated
///   per-isolate directory under [Directory.systemTemp].
/// - On Windows: resolves to `%LOCALAPPDATA%\ThreadStock` (falling back to
///   `path_provider`'s [getApplicationSupportDirectory], `%APPDATA%\ThreadStock`,
///   or system temp).
/// - On Android / iOS / macOS / Linux: initialized at app startup via
///   `path_provider`'s [getApplicationSupportDirectory], with OS environment
///   (`$XDG_CACHE_HOME/ThreadStock`, `$HOME/.local/share/ThreadStock`) and
///   system temp fallbacks when called synchronously before binding init.
abstract final class AppRuntimeStorage {
  /// Test-only override to pin runtime storage to a temporary directory.
  static String? customDirectoryPathForTesting;

  /// Test-only override for the async application-support directory resolver.
  static Future<Directory> Function()? appSupportDirectoryResolverOverride;

  static Directory? _flutterTestIsolatedDir;
  static Directory? _initializedAppSupportDir;

  /// Resolves and caches the OS application support directory at startup via
  /// [appSupportDirectoryResolver] (e.g. `path_provider`'s
  /// `getApplicationSupportDirectory`, injected from `main.dart` so this class
  /// stays pure-Dart VM compatible for cross-process CLI workers).
  /// Safe to call multiple times and safe in headless tests.
  static Future<Directory?> initialize({
    Future<Directory> Function()? appSupportDirectoryResolver,
  }) async {
    try {
      if (customDirectoryPathForTesting != null) {
        return resolveDirectory();
      }

      if (appSupportDirectoryResolverOverride == null &&
          Platform.environment['FLUTTER_TEST'] == 'true') {
        return resolveDirectory();
      }

      if (appSupportDirectoryResolverOverride == null && Platform.isWindows) {
        final localAppData = Platform.environment['LOCALAPPDATA'];
        if (localAppData != null && localAppData.trim().isNotEmpty) {
          final dir = Directory('$localAppData\\ThreadStock');
          if (!dir.existsSync()) dir.createSync(recursive: true);
          _initializedAppSupportDir = dir;
          return dir;
        }
      }

      final resolver =
          appSupportDirectoryResolverOverride ?? appSupportDirectoryResolver;
      if (resolver == null) {
        return resolveDirectory();
      }
      final supportDir = await resolver();
      final resolved =
          (Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
              !supportDir.path.toLowerCase().endsWith('threadstock')
          ? Directory(
              '${supportDir.path}${Platform.pathSeparator}ThreadStock',
            )
          : supportDir;
      if (!resolved.existsSync()) {
        resolved.createSync(recursive: true);
      }
      _initializedAppSupportDir = resolved;
      return resolved;
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'AppRuntimeStorage',
        'path_provider initialization fell back to synchronous OS resolution',
        error,
        stackTrace,
      );
      return resolveDirectory();
    }
  }

  /// Resets test hooks and cached runtime directory state.
  static void resetForTesting() {
    customDirectoryPathForTesting = null;
    appSupportDirectoryResolverOverride = null;
    _initializedAppSupportDir = null;
  }

  /// Resolves and ensures the OS-appropriate ThreadStock runtime directory.
  static Directory? resolveDirectory() {
    try {
      if (customDirectoryPathForTesting != null) {
        final dir = Directory(customDirectoryPathForTesting!);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        return dir;
      }

      if (_initializedAppSupportDir != null) {
        if (!_initializedAppSupportDir!.existsSync()) {
          _initializedAppSupportDir!.createSync(recursive: true);
        }
        return _initializedAppSupportDir;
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

  static bool _isWipeableCacheFileName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('_cache.json') ||
        lower.startsWith('onboarding_progress') ||
        lower.startsWith('pending_') ||
        lower == 'insights_snapshots.json' ||
        lower.startsWith('active_sale_session');
  }

  /// Wipes all session- and tenant-scoped runtime cache files on disk (SEC-9).
  ///
  /// Called during sign-out so a subsequent cashier on a shared Windows POS
  /// terminal never inherits stale cached catalog, onboarding, or draft sale
  /// artifacts from the previous operator.
  static Future<int> wipeAllRuntimeCaches() async {
    var deleted = 0;
    final dirsToClean = <Directory>[];
    final runtimeDir = resolveDirectory();
    if (runtimeDir != null && runtimeDir.existsSync()) {
      dirsToClean.add(runtimeDir);
    }
    if (Platform.environment['FLUTTER_TEST'] != 'true') {
      final legacyConfig = Directory('config');
      if (legacyConfig.existsSync()) {
        dirsToClean.add(legacyConfig);
      }
    }

    for (final dir in dirsToClean) {
      try {
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is! File) continue;
          final baseName = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : entity.path.split(RegExp(r'[/\\]')).last;
          if (!_isWipeableCacheFileName(baseName)) continue;
          try {
            entity.deleteSync();
            deleted++;
          } catch (error, stackTrace) {
            AppLogger.swallowed(
              'AppRuntimeStorage',
              'Failed to delete cache file $baseName during sign-out wipe',
              error,
              stackTrace,
            );
          }
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed(
          'AppRuntimeStorage',
          'Failed to scan runtime directory during sign-out wipe',
          error,
          stackTrace,
        );
      }
    }
    return deleted;
  }
}
