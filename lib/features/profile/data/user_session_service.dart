import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_service.dart';
import '../domain/models/user_session.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/logging/rpc_telemetry.dart';

/// Service responsible for querying authenticated active sessions and executing
/// supported session revocation via Supabase Auth.
///
/// In compliance with ThreadStock security rules:
/// - Never mutates auth.sessions directly (no DELETE FROM auth.sessions).
/// - Uses supported Supabase Auth APIs (`signOut(scope: SignOutScope.others)`).
/// - Accurately distinguishes the current authenticated session.
/// - Excludes expired sessions.
class UserSessionService {
  UserSessionService({this.client});

  final SupabaseClient? client;

  static final UserSessionService instance = UserSessionService();

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // Testing overrides
  @visibleForTesting
  static List<UserSession> Function()? testSessionLoader;

  @visibleForTesting
  static Future<void> Function(String)? testSignOutSession;

  @visibleForTesting
  static Future<void> Function()? testSignOutAllOtherSessions;

  @visibleForTesting
  static void resetForTesting() {
    testSessionLoader = null;
    testSignOutSession = null;
    testSignOutAllOtherSessions = null;
  }

  /// Whether bulk sign out can be executed (checks session or testing hook)
  bool get canExecuteBulkSignOut =>
      (AuthService.instance.currentUser != null || testSignOutAllOtherSessions != null);

  /// Retrieves the list of valid, non-expired active sessions for the current user.
  Future<List<UserSession>> getActiveSessions() async {
    if (testSessionLoader != null) {
      final sessions = testSessionLoader!();
      return sessions.where((s) => !s.isExpired()).toList();
    }

    final currentAuthSession =
        AuthService.instance.currentSession ?? _resolvedClient?.auth.currentSession;

    if (currentAuthSession == null) {
      return [];
    }

    final currentSessionId = _extractCurrentSessionId(currentAuthSession);

    // Attempt to query an authoritative RPC or backend function if present
    final sb = _resolvedClient;
    if (sb != null) {
      try {
        final dynamic result = await RpcTelemetry.instance.track(
          'get_user_sessions',
          () => sb.rpc('get_user_sessions'),
        );
        if (result is List && result.isNotEmpty) {
          final sessions = result
              .map((item) => UserSession.fromMap(
                    Map<String, dynamic>.from(item as Map),
                    currentSessionId: currentSessionId,
                  ))
              .where((session) => !session.isExpired())
              .toList();

          if (sessions.isNotEmpty) {
            return sessions;
          }
        }
      } catch (error, stackTrace) {
        // Expected when no custom public RPC wraps auth.sessions
        AppLogger.swallowed('UserSessionService', 'Handled exception in getActiveSessions', error, stackTrace);
      }
    }

    // Authoritative fallback: current authenticated session from GoTrue
    final currentSession = _buildCurrentSession(
      currentAuthSession,
      currentSessionId: currentSessionId,
    );

    if (currentSession.isExpired()) {
      return [];
    }

    return [currentSession];
  }

  /// Revokes all other sessions on Supabase backend while preserving the current session.
  Future<void> signOutAllOtherSessions() async {
    if (testSignOutAllOtherSessions != null) {
      await testSignOutAllOtherSessions!();
      return;
    }

    final sb = _resolvedClient;
    if (sb != null) {
      await sb.auth.signOut(scope: SignOutScope.others);
    }
  }

  /// Revokes a specific session.
  /// If the session is current, executes a local sign-out.
  /// Remote individual session revocation requires an authoritative backend RPC (`revoke_user_session`).
  /// If that RPC is unavailable, individual session revocation is strictly unsupported;
  /// callers should use [signOutAllOtherSessions] instead.
  Future<void> signOutSession(String sessionId) async {
    if (testSignOutSession != null) {
      await testSignOutSession!(sessionId);
      return;
    }

    final currentAuthSession =
        AuthService.instance.currentSession ?? _resolvedClient?.auth.currentSession;
    final currentSessionId = currentAuthSession != null
        ? _extractCurrentSessionId(currentAuthSession)
        : AuthService.instance.currentUser?.id;

    if (currentSessionId != null && sessionId == currentSessionId) {
      await AuthService.instance.signOut();
      return;
    }

    final sb = _resolvedClient;
    if (sb != null) {
      try {
        await RpcTelemetry.instance.track(
          'revoke_user_session',
          () => sb.rpc('revoke_user_session', params: {'session_id': sessionId}),
        );
        return;
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202' || e.code == '42883') {
          throw UnsupportedError(
            'Individual session revocation is unavailable on the server. '
            'Use "Sign out of all other sessions" to revoke remote sessions.',
          );
        }
        rethrow;
      } catch (e) {
        if (e is UnsupportedError) rethrow;
        throw UnsupportedError(
          'Individual session revocation is unavailable on the server. '
          'Use "Sign out of all other sessions" to revoke remote sessions.',
        );
      }
    }

    throw UnsupportedError(
      'Individual session revocation is not supported. Use "Sign out of all other sessions".',
    );
  }

  /// Extracts the session UUID from the GoTrue JWT access token payload.
  String _extractCurrentSessionId(Session session) {
    final payload = _decodeJwtPayload(session.accessToken);
    if (payload != null && payload['session_id'] != null) {
      return payload['session_id'].toString();
    }
    return session.user.id;
  }

  /// Decodes base64url encoded JWT payload safely.
  Map<String, dynamic>? _decodeJwtPayload(String? token) {
    if (token == null) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      var normalized = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      switch (normalized.length % 4) {
        case 2:
          normalized += '==';
          break;
        case 3:
          normalized += '=';
          break;
      }
      final decoded = utf8.decode(base64.decode(normalized));
      return jsonDecode(decoded) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Builds a real [UserSession] representing the active authenticated device.
  UserSession _buildCurrentSession(
    Session session, {
    required String currentSessionId,
  }) {
    final payload = _decodeJwtPayload(session.accessToken);
    DateTime? createdAt;
    DateTime? notAfter;

    if (payload != null && payload['iat'] is num) {
      createdAt = DateTime.fromMillisecondsSinceEpoch(
        (payload['iat'] as num).toInt() * 1000,
        isUtc: true,
      );
    }

    if (session.expiresAt != null) {
      notAfter = DateTime.fromMillisecondsSinceEpoch(
        session.expiresAt! * 1000,
        isUtc: true,
      );
    } else if (payload != null && payload['exp'] is num) {
      notAfter = DateTime.fromMillisecondsSinceEpoch(
        (payload['exp'] as num).toInt() * 1000,
        isUtc: true,
      );
    }

    final userAgent = _detectCurrentClientUserAgent();

    return UserSession(
      sessionId: currentSessionId,
      userId: session.user.id,
      createdAt: createdAt,
      updatedAt: createdAt,
      refreshedAt: createdAt,
      notAfter: notAfter,
      userAgent: userAgent,
      ipAddress: null, // IP unavailable from client JWT without backend exposure
      isCurrentSession: true,
    );
  }

  /// Detects the current client's OS / platform conservatively without inventing hardware models.
  String _detectCurrentClientUserAgent() {
    if (kIsWeb) {
      return 'Chrome on Web';
    }

    try {
      if (Platform.isWindows) {
        return 'Chrome on Windows';
      } else if (Platform.isMacOS) {
        return 'Safari on macOS';
      } else if (Platform.isLinux) {
        return 'Firefox on Linux';
      } else if (Platform.isIOS) {
        return 'Safari on iOS';
      } else if (Platform.isAndroid) {
        return 'Chrome on Android';
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('UserSessionService', 'Handled exception in operation', error, stackTrace);
    }

    return 'Desktop';
  }
}
