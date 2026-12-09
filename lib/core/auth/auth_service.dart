import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../business/app_bootstrap_service.dart';
import '../business/current_business_service.dart';
import '../config/app_preferences_service.dart';
import '../config/app_runtime_storage.dart';
import '../storage/signed_media_url_service.dart';
import '../../features/inventory/data/location_repository.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import '../../features/profile/data/user_profile_service.dart';
import '../../features/sales/presentation/active_sale_session.dart';
import 'auth_network_utils.dart';
import 'authorization_service.dart';
import 'terminal_session_lock_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum AuthStatus {
  initializing,
  sessionPendingValidation,
  authenticated,
  unauthenticated,
  networkUnavailable,
  sessionInvalid,
}

class AuthService extends ChangeNotifier {
  AuthService({this.client});

  final SupabaseClient? client;

  static final AuthService instance = AuthService();

  SupabaseClient? _testClientOverride;

  SupabaseClient? get _resolvedClient {
    if (_testClientOverride != null) return _testClientOverride;
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void setOverrideClientForTesting(SupabaseClient? client) {
    _testClientOverride = client;
  }

  static int _authGeneration = 0;
  static int get authGeneration => _authGeneration;

  AuthStatus _status = AuthStatus.initializing;
  User? _currentUser;
  Session? _currentSession;
  String? _lastAuthError;
  StreamSubscription<AuthState>? _authSubscription;
  bool _initialized = false;
  String? _validatedSessionToken;
  String? _validatedUserId;

  AuthStatus get status => _status;
  User? get currentUser => _currentUser ?? _resolvedClient?.auth.currentUser;
  Session? get currentSession =>
      _currentSession ?? _resolvedClient?.auth.currentSession;
  String? get lastAuthError => _lastAuthError;
  bool get isAuthenticated =>
      _status == AuthStatus.authenticated && currentUser != null;

  /// Returns true ONLY if there is an active session and user, the session
  /// belongs to the user, the session is not expired, and the session was
  /// successfully validated.
  /// If status is [AuthStatus.authenticated] or [AuthStatus.networkUnavailable],
  /// access is preserved ONLY if the session was explicitly validated.
  bool get hasValidSessionAccess {
    final session = currentSession;
    final user = currentUser;
    if (session == null || user == null) return false;
    if (session.user.id != user.id) return false;
    if (session.isExpired) return false;
    if (!isSessionValidated) return false;
    if (_status == AuthStatus.authenticated) return true;
    if (_status == AuthStatus.networkUnavailable) return true;
    return false;
  }

  /// Returns true ONLY if the current session was successfully validated,
  /// belongs to the current user, matches the validated token, and is not expired.
  bool get isSessionValidated {
    final session = currentSession;
    final user = currentUser;
    if (session == null ||
        user == null ||
        _validatedSessionToken == null ||
        _validatedUserId == null) {
      return false;
    }
    return _validatedSessionToken == session.accessToken &&
        _validatedUserId == user.id &&
        session.user.id == user.id &&
        !session.isExpired;
  }

  void _setSessionValidated(Session? session, User? user) {
    if (session != null &&
        user != null &&
        session.user.id == user.id &&
        !session.isExpired) {
      _validatedSessionToken = session.accessToken;
      _validatedUserId = user.id;
    } else {
      _clearSessionValidation();
    }
  }

  void _clearSessionValidation() {
    _validatedSessionToken = null;
    _validatedUserId = null;
  }

  bool get isInitializing =>
      _status == AuthStatus.initializing ||
      _status == AuthStatus.sessionPendingValidation;
  bool get isNetworkUnavailable => _status == AuthStatus.networkUnavailable;
  bool get isSessionInvalid => _status == AuthStatus.sessionInvalid;
  bool get isUnauthenticated => _status == AuthStatus.unauthenticated;

  /// Initializes authoritative auth state and listens to session changes.
  Future<void> initialize({SupabaseClient? overrideClient}) async {
    final sb = overrideClient ?? _resolvedClient;
    if (sb == null) {
      _status = AuthStatus.unauthenticated;
      _clearSessionValidation();
      _initialized = true;
      notifyListeners();
      return;
    }

    if (_initialized && _authSubscription != null) {
      return;
    }

    try {
      final session = sb.auth.currentSession;
      final user = sb.auth.currentUser;

      if (session != null && user != null) {
        _currentSession = session;
        _currentUser = user;
        // The cached session must not be assumed fully validated until
        // server refresh/verification completes.
        _status = AuthStatus.sessionPendingValidation;
        _clearSessionValidation();
      } else if (_currentUser != null && _status == AuthStatus.authenticated) {
        // Preserve mock/testing authenticated state
      } else {
        _currentSession = null;
        _currentUser = null;
        _status = AuthStatus.unauthenticated;
        _clearSessionValidation();
      }

      await _authSubscription?.cancel();
      _authSubscription = sb.auth.onAuthStateChange.listen(
        (data) {
          _handleAuthStateChange(data.event, data.session);
        },
        onError: (error, stackTrace) {
          AppLogger.warn('AuthService', 'onAuthStateChange stream error: $error');
          _handleAuthStreamError(error);
        },
      );

      _initialized = true;
      _lastAuthError = null;
    } catch (e) {
      AppLogger.warn('AuthService', 'Error during auth initialization: $e');
      if (AuthNetworkUtils.isNetworkError(e)) {
        _status = AuthStatus.networkUnavailable;
      } else {
        _status = AuthStatus.unauthenticated;
      }
      _clearSessionValidation();
      _lastAuthError = e.toString();
    } finally {
      notifyListeners();
    }
  }

  void _handleAuthStreamError(dynamic error) {
    if (AuthNetworkUtils.isNetworkError(error)) {
      AppLogger.warn('AuthService', 'Transient network error on auth stream: $error');
      // Explicitly require a non-null, unexpired session matching the authenticated user
      // before preserving authenticated status.
      // If session is null, expired, missing, or mismatched, authenticated status must NOT be preserved.
      final session = _currentSession;
      final user = currentUser;
      if (_status == AuthStatus.authenticated &&
          user != null &&
          session != null &&
          session.user.id == user.id &&
          !session.isExpired) {
        _lastAuthError = error.toString();
        return;
      }
      _status = AuthStatus.networkUnavailable;
      _lastAuthError = error.toString();
      notifyListeners();
    } else if (AuthNetworkUtils.isDefinitiveInvalidSession(error)) {
      AppLogger.warn('AuthService', 'Definitive invalid session on auth stream: $error');
      setSessionInvalid(error: error.toString());
    } else {
      AppLogger.warn('AuthService', 'Auth stream error: $error');
    }
  }

  void setSessionPendingValidation() {
    _status = AuthStatus.sessionPendingValidation;
    _clearSessionValidation();
    notifyListeners();
  }

  void setAuthenticated({Session? session, User? user}) {
    _authGeneration++;
    if (session != null) _currentSession = session;
    if (user != null) _currentUser = user;
    _status = AuthStatus.authenticated;
    _setSessionValidated(_currentSession, _currentUser);
    _lastAuthError = null;
    notifyListeners();
  }

  void setNetworkUnavailable({String? error}) {
    _status = AuthStatus.networkUnavailable;
    _lastAuthError = error;
    notifyListeners();
  }

  void setSessionInvalid({String? error}) {
    _authGeneration++;
    _currentUser = null;
    _currentSession = null;
    _status = AuthStatus.sessionInvalid;
    _clearSessionValidation();
    _lastAuthError = error;
    notifyListeners();
  }

  void setUnauthenticated() {
    _authGeneration++;
    _currentUser = null;
    _currentSession = null;
    _status = AuthStatus.unauthenticated;
    _clearSessionValidation();
    _lastAuthError = null;
    notifyListeners();
  }

  void _handleAuthStateChange(AuthChangeEvent event, Session? session) {
    AppLogger.debug('AuthService', 'onAuthStateChange event: $event');
    _currentSession = session;
    _currentUser = session?.user;

    switch (event) {
      case AuthChangeEvent.signedIn:
      case AuthChangeEvent.tokenRefreshed:
      case AuthChangeEvent.userUpdated:
        _authGeneration++;
        if (session != null && !session.isExpired) {
          _status = AuthStatus.authenticated;
          _setSessionValidated(session, session.user);
          _lastAuthError = null;
        } else {
          _status = AuthStatus.unauthenticated;
          _clearSessionValidation();
        }
        notifyListeners();
        break;

      case AuthChangeEvent.signedOut:
        _authGeneration++;
        _status = AuthStatus.unauthenticated;
        _clearSessionValidation();
        _currentUser = null;
        _currentSession = null;
        _lastAuthError = null;

        AppLogger.debug('AuthService', 'event=signedOut');
        AppLogger.debug('AuthService', 'user=null');
        AppLogger.debug('AuthService', 'session=null');
        AppLogger.debug('AuthService', 'notifying auth listeners');

        notifyListeners();

        AppBootstrapService.reset();
        AppLogger.debug('Bootstrap', 'reset after signedOut');
        AuthorizationService.instance.reset();
        AppLogger.debug('Authorization', 'cleared');
        CurrentBusinessService.instance.reset();
        AppLogger.debug('Business', 'cleared');
        LocationRepository.reset();
        AppLogger.debug('Location', 'cleared');
        OnboardingRepository.instance.clearCache();
        ActiveSaleSession.instance.clear(preserveLocation: false);
        UserProfileService.instance.clear();
        SignedMediaUrlService.instance.clearCache();
        TerminalSessionLockService.instance.handleSignedOut();
        unawaited(AppPreferencesService.instance.clearAuthDependentCache());
        unawaited(AppRuntimeStorage.wipeAllRuntimeCaches());
        break;

      case AuthChangeEvent.passwordRecovery:
        _status = AuthStatus.authenticated;
        _setSessionValidated(session, session?.user);
        notifyListeners();
        break;

      case AuthChangeEvent.initialSession:
        if (session != null) {
          if (session.isExpired ||
              _status == AuthStatus.sessionPendingValidation) {
            _status = AuthStatus.sessionPendingValidation;
            _clearSessionValidation();
          } else if (_status == AuthStatus.authenticated) {
            _status = AuthStatus.authenticated;
          } else {
            _status = AuthStatus.sessionPendingValidation;
            _clearSessionValidation();
          }
        } else {
          _status = AuthStatus.unauthenticated;
          _clearSessionValidation();
        }
        notifyListeners();
        break;

      default:
        notifyListeners();
        break;
    }
  }

  /// Production sign-in with email and password.
  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client is not available.');
    }

    _lastAuthError = null;
    notifyListeners();

    try {
      final response = await sb.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = response.user;
      final session = response.session;

      if (user != null && session != null) {
        _currentUser = user;
        _currentSession = session;
        _status = AuthStatus.authenticated;
        _setSessionValidated(session, user);
        _lastAuthError = null;
        notifyListeners();
      }

      return response;
    } on AuthException catch (e) {
      _lastAuthError = e.message;
      notifyListeners();
      rethrow;
    } catch (e) {
      _lastAuthError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// Production sign-up with email, password, and full name.
  /// Optionally accepts [username], [phone], and [businessName] which are
  /// stored in user_metadata.
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    String? username,
    String? phone,
    String? businessName,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client is not available.');
    }

    _lastAuthError = null;
    notifyListeners();

    try {
      final meta = <String, dynamic>{'full_name': fullName.trim()};
      if (businessName != null && businessName.trim().isNotEmpty) {
        meta['business_name'] = businessName.trim();
      }
      if (username != null && username.isNotEmpty) {
        meta['username'] = username.trim().toLowerCase();
      }
      if (phone != null && phone.isNotEmpty) {
        meta['phone'] = phone.trim();
      }

      final response = await sb.auth.signUp(
        email: email.trim(),
        password: password,
        data: meta,
      );

      final user = response.user;
      final session = response.session;

      if (user != null && session != null) {
        _currentUser = user;
        _currentSession = session;
        _status = AuthStatus.authenticated;
        _setSessionValidated(session, user);
        _lastAuthError = null;
        notifyListeners();
      }

      return response;
    } on AuthException catch (e) {
      _lastAuthError = e.message;
      notifyListeners();
      rethrow;
    } catch (e) {
      _lastAuthError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// Sends a password reset email.
  Future<void> resetPasswordForEmail({
    required String email,
    String? redirectTo,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client is not available.');
    }

    _lastAuthError = null;
    notifyListeners();

    try {
      await sb.auth.resetPasswordForEmail(email.trim(), redirectTo: redirectTo);
    } on AuthException catch (e) {
      _lastAuthError = e.message;
      notifyListeners();
      rethrow;
    } catch (e) {
      _lastAuthError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// Deletes the authenticated user's account and personal references server-authoritatively.
  Future<void> deleteAccount() async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client is not available.');
    }

    try {
      await sb.rpc('delete_my_account');
    } catch (e) {
      AppLogger.warn('AuthService', 'Error during delete_my_account: $e');
      rethrow;
    } finally {
      await signOut();
    }
  }

  /// Global sign-out: revokes Supabase session, purges in-memory business state,
  /// clears persisted caches, and sets status to unauthenticated.
  Future<void> signOut() async {
    final sb = _resolvedClient;
    try {
      if (sb != null) {
        await sb.auth.signOut();
      }
    } catch (e) {
      AppLogger.warn('AuthService', 'Error during Supabase signOut: $e');
    } finally {
      final wasAlreadyLoggedOut =
          _status == AuthStatus.unauthenticated &&
          _currentUser == null &&
          _currentSession == null;

      _authGeneration++;
      _currentUser = null;
      _currentSession = null;
      _status = AuthStatus.unauthenticated;
      _clearSessionValidation();
      _lastAuthError = null;

      if (!wasAlreadyLoggedOut) {
        AppLogger.debug('AuthService', 'event=signedOut');
        AppLogger.debug('AuthService', 'user=null');
        AppLogger.debug('AuthService', 'session=null');
        AppLogger.debug('AuthService', 'notifying auth listeners');

        notifyListeners();

        AppBootstrapService.reset();
        AppLogger.debug('Bootstrap', 'reset after signedOut');
        AuthorizationService.instance.reset();
        AppLogger.debug('Authorization', 'cleared');
        CurrentBusinessService.instance.reset();
        AppLogger.debug('Business', 'cleared');
        LocationRepository.reset();
        AppLogger.debug('Location', 'cleared');
        OnboardingRepository.instance.clearCache();
        ActiveSaleSession.instance.clear(preserveLocation: false);
        UserProfileService.instance.clear();
        SignedMediaUrlService.instance.clearCache();
        TerminalSessionLockService.instance.handleSignedOut();
        await AppPreferencesService.instance.clearAuthDependentCache();
        await AppRuntimeStorage.wipeAllRuntimeCaches();
      }
    }
  }

  @visibleForTesting
  void setAuthenticatedForTesting({
    User? user,
    Session? session,
    bool sessionValidated = true,
  }) {
    _authGeneration++;
    _currentUser = user;
    _currentSession = session;
    _status = AuthStatus.authenticated;
    if (sessionValidated) {
      _setSessionValidated(session, user);
    } else {
      _clearSessionValidation();
    }
    _lastAuthError = null;
    notifyListeners();
  }

  @visibleForTesting
  void setCachedSessionForTesting({
    User? user,
    Session? session,
    AuthStatus status = AuthStatus.sessionPendingValidation,
    bool sessionValidated = false,
  }) {
    _currentUser = user;
    _currentSession = session;
    _status = status;
    if (sessionValidated) {
      _setSessionValidated(session, user);
    } else {
      _clearSessionValidation();
    }
    notifyListeners();
  }

  @visibleForTesting
  void setUnauthenticatedForTesting() {
    _authGeneration++;
    _currentUser = null;
    _currentSession = null;
    _status = AuthStatus.unauthenticated;
    _clearSessionValidation();
    _lastAuthError = null;
    notifyListeners();
  }

  @visibleForTesting
  void handleAuthStreamErrorForTesting(dynamic error) {
    _handleAuthStreamError(error);
  }

  @visibleForTesting
  void resetForTesting() {
    _authSubscription?.cancel();
    _authSubscription = null;
    _currentUser = null;
    _currentSession = null;
    _status = AuthStatus.initializing;
    _clearSessionValidation();
    _testClientOverride = null;
    _lastAuthError = null;
    _initialized = false;
  }
}
