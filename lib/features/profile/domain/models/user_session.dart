import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Domain model representing an authenticated user session in ThreadStock.
///
/// In Supabase PostgreSQL, sessions are tracked in auth.sessions with fields:
/// - id (uuid)
/// - user_id (uuid)
/// - created_at (timestamptz)
/// - updated_at (timestamptz)
/// - refreshed_at (timestamptz)
/// - user_agent (text)
/// - ip (inet)
/// - not_after (timestamptz)
///
/// Hardware models are never invented; device labels are derived safely from
/// conservative user-agent inspection or explicit client platform detection.
class UserSession {
  const UserSession({
    required this.sessionId,
    this.userId,
    this.createdAt,
    this.updatedAt,
    this.refreshedAt,
    this.notAfter,
    this.userAgent,
    this.ipAddress,
    this.isCurrentSession = false,
  });

  final String sessionId;
  final String? userId;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? refreshedAt;
  final DateTime? notAfter;
  final String? userAgent;
  final String? ipAddress;
  final bool isCurrentSession;

  /// Real session activity timestamp:
  /// Preferred order: refreshed_at -> updated_at -> created_at.
  DateTime? get lastActiveAt => refreshedAt ?? updatedAt ?? createdAt;

  /// Session expiration check respecting not_after.
  bool isExpired({DateTime? now}) {
    if (notAfter == null) return false;
    final currentTime = now ?? DateTime.now();
    return notAfter!.isBefore(currentTime);
  }

  /// Derived conservative browser label: Chrome, Safari, Edge, Firefox, or Unknown browser.
  String get browserLabel => parseBrowser(userAgent);

  /// Derived conservative OS label: macOS, iOS, Windows, Android, Linux, or null.
  String? get osLabel => parseOs(userAgent);

  /// Safe device class label:
  /// e.g. "Chrome on macOS", "Safari on iOS", "Chrome on Windows", "Unknown device".
  /// Never invents specific hardware models like "Apple MacBook Pro" or "iPhone 15 Pro".
  String get safeDeviceLabel => parseSafeDeviceLabel(userAgent);

  /// Format IP safely. Honest values: IP or 'IP unavailable'.
  String get formattedIp {
    if (ipAddress == null || ipAddress!.trim().isEmpty) {
      return 'IP unavailable';
    }
    return ipAddress!.trim();
  }

  /// Format relative last active time:
  /// - Just now (< 1 min)
  /// - X min ago (< 60 min)
  /// - X hours ago (< 24 hours)
  /// - MMM d, h:mm a (>= 24 hours) in local timezone
  String formattedLastActive({DateTime? now}) {
    return formatLastActive(lastActiveAt, now: now);
  }

  /// Icon based on device/OS category.
  IconData get deviceIcon {
    final os = osLabel?.toLowerCase() ?? '';
    final ua = userAgent?.toLowerCase() ?? '';
    if (os == 'ios' || os == 'android' || ua.contains('mobile') || ua.contains('phone')) {
      return Icons.phone_iphone_outlined;
    }
    if (os == 'macos' || os == 'windows' || os == 'linux') {
      return Icons.laptop_outlined;
    }
    return Icons.devices_outlined;
  }

  UserSession copyWith({
    String? sessionId,
    String? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? refreshedAt,
    DateTime? notAfter,
    String? userAgent,
    String? ipAddress,
    bool? isCurrentSession,
  }) {
    return UserSession(
      sessionId: sessionId ?? this.sessionId,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      refreshedAt: refreshedAt ?? this.refreshedAt,
      notAfter: notAfter ?? this.notAfter,
      userAgent: userAgent ?? this.userAgent,
      ipAddress: ipAddress ?? this.ipAddress,
      isCurrentSession: isCurrentSession ?? this.isCurrentSession,
    );
  }

  factory UserSession.fromMap(
    Map<String, dynamic> map, {
    String? currentSessionId,
  }) {
    final id = (map['id'] ?? map['session_id'] ?? '').toString();
    final notAfterRaw = map['not_after'];
    final createdAtRaw = map['created_at'];
    final updatedAtRaw = map['updated_at'];
    final refreshedAtRaw = map['refreshed_at'];

    return UserSession(
      sessionId: id,
      userId: map['user_id']?.toString(),
      createdAt: createdAtRaw != null
          ? DateTime.tryParse(createdAtRaw.toString())
          : null,
      updatedAt: updatedAtRaw != null
          ? DateTime.tryParse(updatedAtRaw.toString())
          : null,
      refreshedAt: refreshedAtRaw != null
          ? DateTime.tryParse(refreshedAtRaw.toString())
          : null,
      notAfter: notAfterRaw != null
          ? DateTime.tryParse(notAfterRaw.toString())
          : null,
      userAgent: map['user_agent']?.toString(),
      ipAddress: map['ip']?.toString() ?? map['ip_address']?.toString(),
      isCurrentSession: currentSessionId != null && id == currentSessionId,
    );
  }

  // ==========================================================
  // Static conservative user-agent and timestamp parsing helpers
  // ==========================================================

  static String parseBrowser(String? userAgent) {
    if (userAgent == null || userAgent.trim().isEmpty) {
      return 'Unknown browser';
    }
    final ua = userAgent.toLowerCase();
    if (ua.contains('edg/') || ua.contains('edge/')) {
      return 'Edge';
    }
    if (ua.contains('opr/') || ua.contains('opera/')) {
      return 'Opera';
    }
    if (ua.contains('crios/')) {
      return 'Chrome';
    }
    if (ua.contains('fxios/')) {
      return 'Firefox';
    }
    if (ua.contains('firefox/')) {
      return 'Firefox';
    }
    if (ua.contains('chrome/') || ua.contains('chromium/')) {
      return 'Chrome';
    }
    if (ua.contains('safari/') || ua.contains('version/')) {
      return 'Safari';
    }
    return 'Unknown browser';
  }

  static String? parseOs(String? userAgent) {
    if (userAgent == null || userAgent.trim().isEmpty) {
      return null;
    }
    final ua = userAgent.toLowerCase();
    if (ua.contains('iphone') ||
        ua.contains('ipad') ||
        ua.contains('ipod') ||
        ua.contains('ios')) {
      return 'iOS';
    }
    if (ua.contains('macintosh') ||
        ua.contains('mac os x') ||
        ua.contains('macos')) {
      return 'macOS';
    }
    if (ua.contains('windows') ||
        ua.contains('win64') ||
        ua.contains('win32')) {
      return 'Windows';
    }
    if (ua.contains('android')) {
      return 'Android';
    }
    if (ua.contains('linux') || ua.contains('x11')) {
      return 'Linux';
    }
    return null;
  }

  static String parseSafeDeviceLabel(String? userAgent) {
    if (userAgent == null || userAgent.trim().isEmpty) {
      return 'Unknown device';
    }
    final browser = parseBrowser(userAgent);
    final os = parseOs(userAgent);

    if (browser != 'Unknown browser' && os != null) {
      return '$browser on $os';
    }
    if (browser != 'Unknown browser' && os == null) {
      return '$browser on Unknown device';
    }
    if (browser == 'Unknown browser' && os != null) {
      return 'Unknown browser on $os';
    }
    return 'Unknown device';
  }

  static String formatLastActive(DateTime? lastActive, {DateTime? now}) {
    if (lastActive == null) return 'Never';
    final current = now ?? DateTime.now();
    final difference = current.difference(lastActive);

    if (difference.inSeconds < 60 || difference.isNegative) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      final mins = difference.inMinutes;
      return '$mins min ago';
    } else if (difference.inHours < 24) {
      final hours = difference.inHours;
      return '$hours ${hours == 1 ? 'hour' : 'hours'} ago';
    } else {
      return DateFormat('MMM d, h:mm a').format(lastActive.toLocal());
    }
  }
}
