import 'package:flutter/foundation.dart';

/// Centralized, timezone-aware date boundary and reporting calculation helper
/// for ThreadStock operational metrics across Overview, Sales, and Dashboard.
///
/// Ensures consistent Day Boundary definition:
/// 1. Selected location timezone when explicitly configured.
/// 2. If null, approved business timezone if configured.
/// 3. If null, device local timezone (DateTime.now().timeZoneOffset) for DISPLAY/DAY BOUNDARY.
/// Never defaults silently to UTC for operational day boundaries.
class ReportingDateHelper {
  const ReportingDateHelper._();

  /// Optional test override for deterministic unit and widget testing.
  @visibleForTesting
  static DateTime? testNowOverride;

  /// Optional test timezone offset override.
  @visibleForTesting
  static Duration? testTzOffsetOverride;

  /// Resolves the effective operational timezone offset according to ThreadStock rules.
  static Duration resolveTimezoneOffset({
    Duration? locationOffset,
    String? locationTimezone,
    String? businessTimezone,
    Duration? explicitOffset,
  }) {
    if (testTzOffsetOverride != null) {
      return testTzOffsetOverride!;
    }
    if (explicitOffset != null) {
      return explicitOffset;
    }
    if (locationOffset != null) {
      return locationOffset;
    }
    if (locationTimezone != null && locationTimezone.trim().isNotEmpty) {
      final parsed = parseTimezoneOffset(locationTimezone);
      if (parsed != null) return parsed;
    }
    if (businessTimezone != null && businessTimezone.trim().isNotEmpty) {
      final parsed = parseTimezoneOffset(businessTimezone);
      if (parsed != null) return parsed;
    }
    // Fallback: device local timezone offset
    return DateTime.now().timeZoneOffset;
  }

  /// Parses standard IANA or offset string into Duration.
  static Duration? parseTimezoneOffset(String? tzString) {
    if (tzString == null || tzString.trim().isEmpty) return null;
    final trimmed = tzString.trim();

    final regex = RegExp(
      r'(?:GMT|UTC)?\s*([+-])(\d{1,2})(?::(\d{2}))?',
      caseSensitive: false,
    );
    final match = regex.firstMatch(trimmed);
    if (match != null) {
      final sign = match.group(1) == '-' ? -1 : 1;
      final hours = int.parse(match.group(2)!);
      final minutes = match.group(3) != null ? int.parse(match.group(3)!) : 0;
      return Duration(minutes: sign * (hours * 60 + minutes));
    }

    final lower = trimmed.toLowerCase();
    if (lower.contains('kolkata') ||
        lower.contains('calcutta') ||
        lower.contains('ist') ||
        lower.contains('india') ||
        lower.contains('asia/kolkata')) {
      return const Duration(hours: 5, minutes: 30);
    }
    if (lower.contains('dubai') ||
        lower.contains('uae') ||
        lower.contains('gst') ||
        lower.contains('asia/dubai')) {
      return const Duration(hours: 4);
    }
    if (lower.contains('singapore') ||
        lower.contains('sgt') ||
        lower.contains('asia/singapore')) {
      return const Duration(hours: 8);
    }
    if (lower.contains('london') ||
        lower.contains('europe/london') ||
        lower.contains('gmt') ||
        lower.contains('utc')) {
      return Duration.zero;
    }
    if (lower.contains('johannesburg') || lower.contains('sast')) {
      return const Duration(hours: 2);
    }
    if (lower.contains('new york') ||
        lower.contains('america/new_york') ||
        lower.contains('est')) {
      return const Duration(hours: -5);
    }
    if (lower.contains('los angeles') ||
        lower.contains('america/los_angeles') ||
        lower.contains('pst')) {
      return const Duration(hours: -8);
    }
    if (lower.contains('chicago') || lower.contains('cst')) {
      return const Duration(hours: -6);
    }
    if (lower.contains('sydney') || lower.contains('aest')) {
      return const Duration(hours: 10);
    }
    return null;
  }

  /// Optional test override setter for deterministic unit and widget testing.
  @visibleForTesting
  static void setDeviceNowForTesting(DateTime? now) {
    testNowOverride = now;
  }

  /// Computes the local "today" day boundaries.
  ///
  /// For Bengaluru (+05:30) on October 10:
  /// - local day: 2026-10-10 00:00:00 through 2026-10-10 23:59:59.999
  /// - UTC range: 2026-10-09 18:30:00 UTC through 2026-10-10 18:29:59.999 UTC
  static ReportingDayBoundary todayBoundary({
    Duration? tzOffset,
    DateTime? nowOverride,
    String? locationTimezone,
    String? businessTimezone,
  }) {
    final effectiveTz = tzOffset ??
        resolveTimezoneOffset(
          locationTimezone: locationTimezone,
          businessTimezone: businessTimezone,
        );
    final effectiveNow = nowOverride ?? testNowOverride ?? DateTime.now();

    // Convert current moment to local business time
    final nowUtc = effectiveNow.toUtc();
    final nowBusiness = nowUtc.add(effectiveTz);

    final localDate = DateTime.utc(
      nowBusiness.year,
      nowBusiness.month,
      nowBusiness.day,
    );

    // Local day start & end in UTC
    final startUtc = localDate.subtract(effectiveTz);
    final endUtc = localDate.add(const Duration(days: 1)).subtract(effectiveTz);

    return ReportingDayBoundary(
      localDate: localDate,
      localDateIso: formatIsoDate(localDate),
      startUtc: startUtc,
      endUtc: endUtc,
      tzOffset: effectiveTz,
    );
  }

  /// Determines if an event timestamp (UTC or local) occurred during "today" in local business time.
  static bool isEventToday(
    DateTime eventTime, {
    Duration? tzOffset,
    DateTime? nowOverride,
  }) {
    final boundary = todayBoundary(
      tzOffset: tzOffset,
      nowOverride: nowOverride,
    );
    final eventUtc = eventTime.toUtc();
    return !eventUtc.isBefore(boundary.startUtc) && eventUtc.isBefore(boundary.endUtc);
  }

  /// Computes the local calendar bucket date (normalized to YYYY-MM-DD UTC midnight)
  /// for any event timestamp given the timezone offset.
  static DateTime eventBucketDate(DateTime eventTime, {Duration? tzOffset}) {
    final effectiveTz = tzOffset ?? resolveTimezoneOffset();
    final eventUtc = eventTime.toUtc();
    final localTime = eventUtc.add(effectiveTz);
    return DateTime.utc(localTime.year, localTime.month, localTime.day);
  }

  /// Formats date to 'YYYY-MM-DD'.
  static String formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

/// Immutable container holding exact day boundary moments in both local date
/// and authoritative UTC timestamps.
class ReportingDayBoundary {
  final DateTime localDate;
  final String localDateIso;
  final DateTime startUtc;
  final DateTime endUtc;
  final Duration tzOffset;

  const ReportingDayBoundary({
    required this.localDate,
    required this.localDateIso,
    required this.startUtc,
    required this.endUtc,
    required this.tzOffset,
  });

  /// Checks if a UTC or local moment falls within the [startUtc, endUtc) interval.
  bool contains(DateTime moment) {
    final utc = moment.toUtc();
    return !utc.isBefore(startUtc) && utc.isBefore(endUtc);
  }

  @override
  String toString() =>
      'ReportingDayBoundary(local: $localDateIso, startUtc: $startUtc, endUtc: $endUtc, tz: $tzOffset)';
}
