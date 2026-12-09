import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

enum AuthErrorCategory { transientNetwork, definitiveInvalidSession, other }

/// Utility for detecting and categorizing authentication and network errors.
class AuthNetworkUtils {
  const AuthNetworkUtils._();

  /// Determines whether [error] represents a transient network or DNS failure.
  static bool isNetworkError(dynamic error) {
    if (error == null) return false;

    if (error is AuthRetryableFetchException) return true;
    if (error is SocketException) return true;
    if (error is TimeoutException) return true;
    if (error is HttpException) return true;

    final str = error.toString().toLowerCase();

    // DNS / Host lookup failure
    if (str.contains('failed host lookup') ||
        str.contains('no address associated with hostname') ||
        str.contains('temporary failure in name resolution') ||
        str.contains('nodename nor servname provided')) {
      return true;
    }

    // Connection failures & timeouts
    if (str.contains('connection refused') ||
        str.contains('connection reset') ||
        str.contains('connection closed') ||
        str.contains('connection failed') ||
        str.contains('network is unreachable') ||
        str.contains('timed out') ||
        str.contains('timeout') ||
        str.contains('handshake failed') ||
        str.contains('handshakeexception') ||
        str.contains('socketexception') ||
        str.contains('clientexception') ||
        str.contains('authretryablefetchexception') ||
        str.contains('os error') ||
        str.contains('errno')) {
      return true;
    }

    // Gotrue fetch wrapper message when network failed during token refresh
    if (str.contains('access token is expired and refreshing failed') &&
        (str.contains('failed host lookup') ||
            str.contains('socket') ||
            str.contains('network') ||
            str.contains('connect') ||
            str.contains('statuscode: null') ||
            str.contains('status code: null'))) {
      return true;
    }

    return false;
  }

  /// Determines whether [error] represents a definitive invalid or deleted session.
  /// Examples: user not found, invalid refresh token, token revoked.
  static bool isDefinitiveInvalidSession(dynamic error) {
    if (error == null) return false;
    // Transient network failure must NEVER be classified as invalid session.
    if (isNetworkError(error)) return false;

    final str = error.toString().toLowerCase();

    if (str.contains('invalid refresh token') ||
        str.contains('invalid_grant') ||
        str.contains('already used') ||
        str.contains('user not found') ||
        str.contains('user_not_found') ||
        str.contains('session not found') ||
        str.contains('session_not_found') ||
        str.contains('revoked session') ||
        str.contains('token revoked') ||
        str.contains('invalid_token') ||
        str.contains('token is expired and refreshing failed') ||
        str.contains('invalid claim')) {
      return true;
    }

    if (error is AuthException) {
      final code = error.statusCode;
      if (code == '400' || code == '401' || code == '403' || code == '404') {
        if (str.contains('grant') ||
            str.contains('refresh') ||
            str.contains('user') ||
            str.contains('session') ||
            str.contains('token') ||
            str.contains('invalid') ||
            str.contains('not found')) {
          return true;
        }
      }
    }

    return false;
  }

  /// Categorizes [error] into transient network, definitive invalid session, or other.
  static AuthErrorCategory categorize(dynamic error) {
    if (isNetworkError(error)) return AuthErrorCategory.transientNetwork;
    if (isDefinitiveInvalidSession(error)) {
      return AuthErrorCategory.definitiveInvalidSession;
    }
    return AuthErrorCategory.other;
  }
}
