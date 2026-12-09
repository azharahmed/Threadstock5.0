// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/transfers/data/transfers_repository.dart';
import '../auth/auth_bootstrap.dart';
import '../auth/auth_service.dart';
import '../auth/authorization_service.dart';
import '../network/verification_http_transport.dart';
import '../services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class AppConfigurationException implements Exception {
  const AppConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppEnvironment {
  const AppEnvironment._();

  static const bool _compileTimeVerificationMode = bool.fromEnvironment(
    'THREADSTOCK_VERIFICATION_MODE',
    defaultValue: false,
  );

  static bool _supabaseInitialized = false;
  static bool _verificationProcessLocked = false;
  static bool _isVerificationMode = false;
  static String _supabaseUrlValue = '';
  static String _supabasePublishableKeyValue = '';

  static bool get isVerificationMode =>
      _verificationProcessLocked || _isVerificationMode;
  static bool get isVerificationProcessLocked => _verificationProcessLocked;

  /// Activates the immutable, irreversible verification mode lock for the process.
  /// Once activated, it cannot be deactivated for the lifetime of this process.
  static void activateVerificationProcessLock() {
    _isVerificationMode = true;
    _verificationProcessLocked = true;
    TransfersRepository.enableVerificationMode();
  }

  @visibleForTesting
  static void setVerificationModeForTesting(bool value) {
    if (_verificationProcessLocked && !value) {
      throw StateError(
        'Cannot disable verification mode: process lock is active and irreversible.',
      );
    }
    _isVerificationMode = value;
    if (value) {
      TransfersRepository.enableVerificationMode();
    }
  }

  static const bool _compileTimeAllowSingleOwnerLogin = bool.fromEnvironment(
    'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN',
    defaultValue: false,
  );

  static bool? _productionAllowSingleOwnerLogin;
  static bool _allowSingleOwnerLogin = false;
  static bool get isSingleOwnerLoginAllowed => _allowSingleOwnerLogin;

  /// Production configuration option for single owner login opt-in.
  /// Defaults to false. Read during [initializeSupabase].
  /// Can only be enabled in verification mode against http://127.0.0.1:55321.
  static void configureSingleOwnerLogin({required bool allow}) {
    if (_supabaseInitialized) {
      throw StateError(
        'Cannot configure single owner login after Supabase has been initialized.',
      );
    }
    _productionAllowSingleOwnerLogin = allow;
  }

  static http.Client? _activeHttpClient;
  static http.Client? get activeHttpClient => _activeHttpClient;

  /// Returns the [VerificationHttpTransport] configured and used by production initialization.
  static VerificationHttpTransport? get activeVerificationTransport =>
      _activeHttpClient is VerificationHttpTransport
          ? _activeHttpClient as VerificationHttpTransport
          : null;

  @visibleForTesting
  static void setAllowSingleOwnerLoginForTesting(bool value) {
    _allowSingleOwnerLogin = value;
  }

  @visibleForTesting
  static void resetForTesting() {
    _verificationProcessLocked = false;
    _isVerificationMode = false;
    _allowSingleOwnerLogin = false;
    _productionAllowSingleOwnerLogin = null;
    _supabaseInitialized = false;
    _supabaseUrlValue = '';
    _supabasePublishableKeyValue = '';
    _activeHttpClient = null;
    TransfersRepository.resetVerificationModeForTesting();
  }

  static String get supabaseUrl => _supabaseUrlValue.trim();

  static String get supabasePublishableKey =>
      _supabasePublishableKeyValue.trim();

  /// Authoritative validator for target Supabase URL.
  /// When [isVerificationMode] is true, enforces the exact approved origin:
  /// `http://127.0.0.1:55321` and strictly rejects alternate schemes, ports,
  /// userinfo, unexpected paths/query/fragment, and remote targets before client initialization.
  /// In ordinary mode ([isVerificationMode] is false), ordinary rules apply.
  static Uri validateTargetUrl(String url, {required bool isVerificationMode}) {
    final normalized = url.trim();
    if (normalized.isEmpty) {
      throw const AppConfigurationException('Target URL cannot be empty.');
    }

    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw AppConfigurationException('Invalid URL format: "$url".');
    }

    if (isVerificationMode) {
      // 1. Exact scheme http
      if (uri.scheme.toLowerCase() != 'http') {
        throw AppConfigurationException(
          'Verification mode target must use scheme "http", received "${uri.scheme}".',
        );
      }

      // 2. Reject remote targets and enforce exact approved host: 127.0.0.1
      if (uri.host != '127.0.0.1') {
        throw AppConfigurationException(
          'Verification mode target must be "127.0.0.1", received "${uri.host}".',
        );
      }

      // 3. Exact approved port: 55321
      if (uri.port != 55321) {
        throw AppConfigurationException(
          'Verification mode target port must be 55321, received ${uri.port}.',
        );
      }

      // 4. Reject userinfo
      if (uri.userInfo.isNotEmpty) {
        throw const AppConfigurationException(
          'Verification mode target cannot contain user credentials.',
        );
      }

      // 5. Reject unexpected paths
      if (uri.path.isNotEmpty && uri.path != '/') {
        throw AppConfigurationException(
          'Verification mode target must not specify subpaths, received "${uri.path}".',
        );
      }

      // 6. Reject query parameters
      if (uri.hasQuery) {
        throw const AppConfigurationException(
          'Verification mode target must not contain query parameters.',
        );
      }

      // 7. Reject fragment
      if (uri.hasFragment) {
        throw const AppConfigurationException(
          'Verification mode target must not contain fragment.',
        );
      }

      return uri;
    } else {
      // Ordinary mode validation
      final isLocal = uri.host == '127.0.0.1' || uri.host == 'localhost';
      if (uri.scheme.toLowerCase() != 'https' && !isLocal) {
        throw const AppConfigurationException(
          'Ordinary mode targets must use HTTPS unless targeting localhost/127.0.0.1.',
        );
      }
      if (!isLocal && !uri.host.contains('.')) {
        throw const AppConfigurationException(
          'Ordinary mode remote host must contain a valid domain.',
        );
      }
      return uri;
    }
  }

  static Uri? get validatedSupabaseUrl {
    final value = supabaseUrl;
    if (value.isEmpty) {
      return null;
    }
    try {
      return validateTargetUrl(value, isVerificationMode: isVerificationMode);
    } catch (_) {
      return null;
    }
  }

  static bool _supabaseDisposing = false;

  @visibleForTesting
  static Future<void> disposeForTesting() async {
    final wasInitialized = _supabaseInitialized;
    resetForTesting();
    if (wasInitialized && !_supabaseDisposing) {
      _supabaseDisposing = true;
      try {
        Supabase.instance.client.auth.stopAutoRefresh();
        unawaited(Supabase.instance.dispose().catchError((_) {}));
      } catch (error, stackTrace) {
        AppLogger.swallowed('AppEnvironment', 'Handled exception in disposeForTesting', error, stackTrace);
      } finally {
        _supabaseDisposing = false;
      }
    }
    AuthService.instance.resetForTesting();
    AuthBootstrapService.resetForTesting();
    AuthorizationService.instance.resetForTesting();
  }

  static Future<void> initializeSupabase({
    bool? allowSingleOwnerLogin,
    http.Client? httpClientOverride,
    Map<String, dynamic>? configOverride,
    LocalStorage? localStorageOverride,
  }) async {
    if (_supabaseInitialized) {
      return;
    }

    final config = await _RuntimeSupabaseConfig.load(
      allowSingleOwnerLoginOverride: allowSingleOwnerLogin,
      configOverride: configOverride,
    );
    _supabaseUrlValue = config.url;
    _supabasePublishableKeyValue = config.publishableKey;

    if (config.isVerificationMode) {
      activateVerificationProcessLock();
    }
    _allowSingleOwnerLogin = config.allowSingleOwnerLogin;

    final url = validatedSupabaseUrl;
    final key = supabasePublishableKey;

    if (url == null || !_isValidPublishableKey(key)) {
      throw const AppConfigurationException(
        'ThreadStock configuration is invalid.\n'
        'Check the workspace connection settings and restart the application.',
      );
    }

    final httpClient = isVerificationMode
        ? (httpClientOverride is VerificationHttpTransport
            ? httpClientOverride
            : VerificationHttpTransport(
                inner: httpClientOverride,
                allowSingleOwnerLogin: _allowSingleOwnerLogin,
              ))
        : httpClientOverride;

    final authOptions = localStorageOverride != null
        ? FlutterAuthClientOptions(localStorage: localStorageOverride)
        : const FlutterAuthClientOptions();

    _activeHttpClient = httpClient;

    await Supabase.initialize(
      url: url.toString(),
      publishableKey: key,
      httpClient: httpClient,
      authOptions: authOptions,
    );
    _supabaseInitialized = true;

    // Initialize authoritative authentication state
    await AuthService.instance.initialize();
  }

  static bool _isValidPublishableKey(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      return false;
    }

    final lower = normalized.toLowerCase();
    if (lower.contains('service_role') ||
        lower.contains('sb_secret_') ||
        lower.contains('postgresql://') ||
        lower.contains('jwt') ||
        lower.contains('database password') ||
        lower.contains('password') ||
        lower.contains('secret')) {
      return false;
    }

    if (normalized.startsWith('sb_publishable_') &&
        normalized.length > 'sb_publishable_'.length) {
      return true;
    }

    return false;
  }
}

class _RuntimeSupabaseConfig {
  const _RuntimeSupabaseConfig({
    required this.url,
    required this.publishableKey,
    required this.isVerificationMode,
    required this.allowSingleOwnerLogin,
  });

  final String url;
  final String publishableKey;
  final bool isVerificationMode;
  final bool allowSingleOwnerLogin;

  static Future<_RuntimeSupabaseConfig> load({
    bool? allowSingleOwnerLoginOverride,
    Map<String, dynamic>? configOverride,
  }) async {
    Map<String, dynamic> map;
    if (configOverride != null) {
      map = Map<String, dynamic>.from(configOverride);
    } else {
      final configFile = _resolveConfigFile();
      if (configFile == null) {
        throw const AppConfigurationException(
          'ThreadStock configuration is incomplete.\n'
          'Supabase configuration file was not found.\n\n'
          'Expected:\n'
          'config/supabase.local.json',
        );
      }

      final file = File(configFile);
      if (!await file.exists()) {
        throw const AppConfigurationException(
          'ThreadStock configuration is incomplete.\n'
          'Supabase configuration file was not found.\n\n'
          'Expected:\n'
          'config/supabase.local.json',
        );
      }

      try {
        final jsonContent = await file.readAsString();
        final decoded = JsonResponseHelper.decodeJsonResponse<dynamic>(
          jsonContent,
          source: 'AppEnvironment.loadConfig ($configFile)',
        );
        if (decoded is! Map<String, dynamic>) {
          throw const AppConfigurationException(
            'ThreadStock configuration is invalid.\n'
            'Check the workspace connection settings and restart the application.',
          );
        }

        map = Map<String, dynamic>.from(decoded);
      } on FormatException {
        throw const AppConfigurationException(
          'ThreadStock configuration is invalid.\n'
          'Check the workspace connection settings and restart the application.',
        );
      }
    }

    final url = _readRequiredField(map, 'SUPABASE_URL');
    final publishableKey = _readRequiredField(
      map,
      'SUPABASE_PUBLISHABLE_KEY',
    );

    final normalizedUrl = url.trim();
    final normalizedKey = publishableKey.trim();

    final bool verificationRequested =
        AppEnvironment._compileTimeVerificationMode ||
        map['THREADSTOCK_VERIFICATION_MODE'] == true ||
        map['VERIFICATION_MODE'] == true;

    // Authoritative target validation
    AppEnvironment.validateTargetUrl(
      normalizedUrl,
      isVerificationMode: verificationRequested,
    );

    final bool allowSingleOwnerLoginRequested =
        allowSingleOwnerLoginOverride ??
        AppEnvironment._productionAllowSingleOwnerLogin ??
        (AppEnvironment._compileTimeAllowSingleOwnerLogin ||
            map['THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN'] == true ||
            map['ALLOW_SINGLE_OWNER_LOGIN'] == true);

    if (allowSingleOwnerLoginRequested) {
      if (!verificationRequested) {
        throw const AppConfigurationException(
          'Single owner login is only permitted when verification mode is active.',
        );
      }
      final parsedUri = Uri.parse(normalizedUrl);
      if (parsedUri.scheme.toLowerCase() != 'http' ||
          parsedUri.host != '127.0.0.1' ||
          parsedUri.port != 55321) {
        throw const AppConfigurationException(
          'Single owner login is only permitted against http://127.0.0.1:55321.',
        );
      }
    }

    if (!AppEnvironment._isValidPublishableKey(normalizedKey)) {
      throw const AppConfigurationException(
        'ThreadStock configuration is invalid.\n'
        'Check the workspace connection settings and restart the application.',
      );
    }

    return _RuntimeSupabaseConfig(
      url: normalizedUrl,
      publishableKey: normalizedKey,
      isVerificationMode: verificationRequested,
      allowSingleOwnerLogin: allowSingleOwnerLoginRequested,
    );
  }

  static String? _resolveConfigFile() {
    final workingDirectory = Directory.current.path;
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final roots = <String>{
      workingDirectory,
      executableDirectory,
      _parentDirectory(executableDirectory),
      _parentDirectory(_parentDirectory(executableDirectory)),
    };

    for (final root in roots) {
      final candidate = _joinPath(root, 'config', 'supabase.local.json');
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }

    return null;
  }

  static String _readRequiredField(Map<String, dynamic> map, String key) {
    final value = map[key] ?? map[key.toLowerCase()] ?? map[key.toUpperCase()];
    if (value is! String) {
      throw const AppConfigurationException(
        'ThreadStock configuration is invalid.\n'
        'Check the workspace connection settings and restart the application.',
      );
    }

    return value;
  }

  static String _joinPath(String base, String segment1, String segment2) {
    final cleanBase = base.endsWith(Platform.pathSeparator)
        ? base.substring(0, base.length - 1)
        : base;
    return '$cleanBase${Platform.pathSeparator}$segment1${Platform.pathSeparator}$segment2';
  }

  static String _parentDirectory(String path) {
    final normalized = path
        .replaceAll('/', Platform.pathSeparator)
        .replaceAll('\\', Platform.pathSeparator);
    final segments = normalized.split(Platform.pathSeparator);
    if (segments.length <= 1) {
      return path;
    }
    segments.removeLast();
    return segments.join(Platform.pathSeparator);
  }
}
