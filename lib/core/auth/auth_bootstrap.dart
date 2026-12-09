import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../business/app_bootstrap_service.dart';
import '../business/current_business_service.dart';
import '../config/app_preferences_service.dart';
import '../../features/inventory/data/location_repository.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import '../../features/sales/presentation/active_sale_session.dart';
import 'auth_network_utils.dart';
import 'auth_service.dart';
import 'authorization_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum AuthValidationResult {
  valid,
  networkError,
  invalidSession,
  unauthenticated,
}

/// Service responsible for validating cached authenticated sessions on startup.
/// Automatic anonymous sign-ins have been completely removed.
class AuthBootstrapService {
  const AuthBootstrapService._();

  static bool _initialized = false;
  static bool get isInitialized => _initialized;

  static String? _lastAuthError;
  static String? get lastAuthError => _lastAuthError;

  static Future<AuthValidationResult>? _inFlightValidation;

  static SupabaseClient? _getClient(SupabaseClient? client) {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Single-flight session validation to prevent startup race conditions or storms.
  static Future<AuthValidationResult> validateSession({
    SupabaseClient? client,
  }) {
    if (_inFlightValidation != null) {
      AppLogger.debug('AuthBootstrap', 'Reusing in-flight session validation Future.');
      return _inFlightValidation!;
    }

    final future = _doValidateSession(client: client).whenComplete(() {
      _inFlightValidation = null;
    });

    _inFlightValidation = future;
    return future;
  }

  static Future<AuthValidationResult> _doValidateSession({
    SupabaseClient? client,
  }) async {
    final sb = _getClient(client);
    if (sb == null) {
      if (AuthService.instance.isAuthenticated) {
        AppLogger.debug('AuthBootstrap', 'cachedSession=true');
        AppLogger.debug('AuthBootstrap', 'tokenExpired=false');
        AppLogger.debug('AuthBootstrap', 'validation=valid');
        _initialized = true;
        return AuthValidationResult.valid;
      }
      if (AuthService.instance.isNetworkUnavailable) {
        AppLogger.debug('AuthBootstrap', 'cachedSession=true');
        AppLogger.debug('AuthBootstrap', 'tokenExpired=true');
        AppLogger.debug('AuthBootstrap', 'validation=network_error');
        _initialized = true;
        return AuthValidationResult.networkError;
      }
      if (AuthService.instance.isSessionInvalid) {
        AppLogger.debug('AuthBootstrap', 'cachedSession=true');
        AppLogger.debug('AuthBootstrap', 'tokenExpired=true');
        AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
        _initialized = true;
        return AuthValidationResult.invalidSession;
      }
      AppLogger.debug('AuthBootstrap', 'cachedSession=false');
      AppLogger.debug('AuthBootstrap', 'tokenExpired=false');
      _initialized = true;
      AuthService.instance.setUnauthenticated();
      return AuthValidationResult.unauthenticated;
    }

    Session? session;
    try {
      session = sb.auth.currentSession ?? AuthService.instance.currentSession;
    } catch (e) {
      AppLogger.warn('AuthBootstrap', 'Error reading currentSession: $e');
    }

    final user = AuthService.instance.currentUser ?? sb.auth.currentUser;
    if (session == null &&
        user != null &&
        AuthService.instance.isAuthenticated) {
      AppLogger.debug('AuthBootstrap', 'cachedSession=true');
      AppLogger.debug('AuthBootstrap', 'tokenExpired=false');
      AppLogger.debug('AuthBootstrap', 'validation=valid');
      _initialized = true;
      return AuthValidationResult.valid;
    }

    final cachedSession = session != null;
    AppLogger.debug('AuthBootstrap', 'cachedSession=$cachedSession');

    if (!cachedSession) {
      AppLogger.debug('AuthBootstrap', 'tokenExpired=false');
      _initialized = true;
      AuthService.instance.setUnauthenticated();
      return AuthValidationResult.unauthenticated;
    }

    final bool tokenExpired = session.isExpired;
    AppLogger.debug('AuthBootstrap', 'tokenExpired=$tokenExpired');
    AppLogger.debug('AuthBootstrap', 'validation=starting');

    try {
      if (tokenExpired) {
        // Attempt to refresh the expired access token
        final response = await sb.auth.refreshSession();
        if (response.session != null && response.user != null) {
          AppLogger.debug('AuthBootstrap', 'validation=valid');
          _initialized = true;
          _lastAuthError = null;
          AuthService.instance.setAuthenticated(
            session: response.session,
            user: response.user,
          );
          return AuthValidationResult.valid;
        } else {
          AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
          _initialized = true;
          await _purgeInvalidSession(
            sb,
            error: 'Session refresh returned empty payload',
          );
          return AuthValidationResult.invalidSession;
        }
      } else {
        // Token is still within expiry window; verify user still exists server-authoritatively
        try {
          final userResponse = await sb.auth.getUser();
          if (userResponse.user != null) {
            AppLogger.debug('AuthBootstrap', 'validation=valid');
            _initialized = true;
            _lastAuthError = null;
            AuthService.instance.setAuthenticated(
              session: session,
              user: userResponse.user,
            );
            return AuthValidationResult.valid;
          } else {
            AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
            _initialized = true;
            await _purgeInvalidSession(sb, error: 'getUser returned null user');
            return AuthValidationResult.invalidSession;
          }
        } catch (getUserError) {
          if (AuthNetworkUtils.isNetworkError(getUserError)) {
            AppLogger.debug('AuthBootstrap', 'validation=network_error');
            _initialized = true;
            _lastAuthError = getUserError.toString();
            AuthService.instance.setNetworkUnavailable(
              error: getUserError.toString(),
            );
            return AuthValidationResult.networkError;
          } else if (AuthNetworkUtils.isDefinitiveInvalidSession(
                getUserError,
              ) ||
              getUserError is AuthException) {
            AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
            _initialized = true;
            await _purgeInvalidSession(sb, error: getUserError.toString());
            return AuthValidationResult.invalidSession;
          } else {
            AppLogger.debug('AuthBootstrap', 'validation=network_error');
            _initialized = true;
            _lastAuthError = getUserError.toString();
            AuthService.instance.setNetworkUnavailable(
              error: getUserError.toString(),
            );
            return AuthValidationResult.networkError;
          }
        }
      }
    } catch (e) {
      if (AuthNetworkUtils.isNetworkError(e)) {
        AppLogger.debug('AuthBootstrap', 'validation=network_error');
        _initialized = true;
        _lastAuthError = e.toString();
        // Transient network failure must NEVER sign out the user
        AuthService.instance.setNetworkUnavailable(error: e.toString());
        return AuthValidationResult.networkError;
      } else if (AuthNetworkUtils.isDefinitiveInvalidSession(e) ||
          e is AuthException) {
        AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
        _initialized = true;
        await _purgeInvalidSession(sb, error: e.toString());
        return AuthValidationResult.invalidSession;
      } else {
        // Unknown error - check if message looks like network or auth
        final category = AuthNetworkUtils.categorize(e);
        if (category == AuthErrorCategory.transientNetwork) {
          AppLogger.debug('AuthBootstrap', 'validation=network_error');
          _initialized = true;
          _lastAuthError = e.toString();
          AuthService.instance.setNetworkUnavailable(error: e.toString());
          return AuthValidationResult.networkError;
        } else {
          AppLogger.debug('AuthBootstrap', 'validation=invalid_session');
          _initialized = true;
          await _purgeInvalidSession(sb, error: e.toString());
          return AuthValidationResult.invalidSession;
        }
      }
    }
  }

  /// Purges stale credentials and auth-dependent caches when a session is definitively invalid or deleted.
  static Future<void> _purgeInvalidSession(
    SupabaseClient sb, {
    String? error,
  }) async {
    _lastAuthError = error;
    try {
      await sb.auth.signOut();
    } catch (error, stackTrace) {
      AppLogger.swallowed('AuthBootstrap', 'Handled exception in _purgeInvalidSession', error, stackTrace);
    }

    await AppPreferencesService.instance.clearAuthDependentCache();
    AppBootstrapService.reset();
    AuthorizationService.instance.reset();
    CurrentBusinessService.instance.reset();
    LocationRepository.reset();
    OnboardingRepository.instance.clearCache();
    ActiveSaleSession.instance.clear(preserveLocation: false);
    AuthService.instance.setSessionInvalid(error: error);
  }

  /// Restores an existing authenticated Supabase session at startup if present.
  /// If no valid session is present, returns null so the user is routed to /login.
  static Future<User?> initializeAuthSession({SupabaseClient? client}) async {
    final result = await validateSession(client: client);
    if (result == AuthValidationResult.valid) {
      return AuthService.instance.currentUser;
    }
    return null;
  }

  /// Backward-compatible alias for existing call sites.
  static Future<User?> initializeSilentAuth({SupabaseClient? client}) async {
    return initializeAuthSession(client: client);
  }

  @visibleForTesting
  static void resetForTesting() {
    _initialized = false;
    _lastAuthError = null;
    _inFlightValidation = null;
  }
}
