import 'package:supabase_flutter/supabase_flutter.dart';

/// Formats low-level auth and network exceptions into user-friendly error messages.
/// Ensures raw exception details and technical error codes are not exposed to users.
class AuthErrorFormatter {
  static String format(dynamic error) {
    if (error == null) return '';

    final rawMessage = error is AuthException
        ? error.message
        : error.toString();
    final lower = rawMessage.toLowerCase();

    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials') ||
        lower.contains('invalid grant') ||
        lower.contains('invalid email or password')) {
      return 'Email or password is incorrect.';
    }
    if (lower.contains('user already registered') ||
        lower.contains('already registered') ||
        lower.contains('user already exists')) {
      return 'An account with this email address already exists.';
    }
    if (lower.contains('password should be at least')) {
      return 'Password must be at least 8 characters.';
    }
    if (lower.contains('session') && lower.contains('expired') ||
        lower.contains('jwt') ||
        lower.contains('token expired')) {
      return 'Your session has expired. Please sign in again.';
    }
    if (lower.contains('rate limit') || lower.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection refused') ||
        lower.contains('connection timed out') ||
        lower.contains('network') ||
        lower.contains('connection')) {
      return "We couldn't reach ThreadStock. Check your connection and try again.";
    }

    if (error is AuthException) {
      return error.message;
    }

    // Strip generic Exception: prefix
    return rawMessage.replaceFirst(RegExp(r'^(Exception|Error):\s*'), '');
  }
}
