import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

/// Log severity levels for ThreadStock structured telemetry and error reporting.
enum AppLogLevel { debug, info, warn, error, fatal }

/// Immutable structured log entry captured by [AppLogger].
class AppLogRecord {
  const AppLogRecord({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.error,
    this.stackTrace,
    this.context,
  });

  final DateTime timestamp;
  final AppLogLevel level;
  final String tag;
  final String message;
  final String? error;
  final String? stackTrace;
  final Map<String, Object?>? context;

  Map<String, Object?> toJson() => {
        'ts': timestamp.toUtc().toIso8601String(),
        'level': level.name,
        'tag': tag,
        'message': message,
        if (error != null) 'error': error,
        if (stackTrace != null) 'stack': stackTrace,
        if (context != null && context!.isNotEmpty) 'ctx': context,
      };
}

/// Optional external crash-reporter sink (e.g., Sentry / Crashlytics / HTTP collector).
abstract class CrashReporterSink {
  void recordLog(AppLogRecord record);
  void recordException(
    Object error,
    StackTrace? stackTrace, {
    required String tag,
    String? reason,
    bool fatal = false,
    Map<String, Object?>? context,
  });
}

/// Centralized structured logger and crash-reporting facade for ThreadStock.
///
/// Guarantees:
/// - Redacts bearer tokens, JWTs, Supabase keys, and email/password secrets
///   before emitting logs or storing diagnostic breadcrumbs.
/// - Retains a bounded in-memory ring buffer of recent records for support/QA
///   diagnostics without unbounded memory growth.
/// - Emits debug/info console output only in debug/profile builds (`!kReleaseMode`),
///   while forwarding warn/error/fatal events to any configured [CrashReporterSink].
class AppLogger {
  AppLogger._();

  static const int _maxRingBufferEntries = 250;
  static const bool _isReleaseMode = bool.fromEnvironment('dart.vm.product');
  static final ListQueue<AppLogRecord> _ringBuffer = ListQueue<AppLogRecord>();
  static CrashReporterSink? _crashReporter;
  static void Function(String message)? _consolePrinter;

  static final RegExp _jwtPattern = RegExp(
    r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}',
  );
  static final RegExp _supabaseKeyPattern = RegExp(
    r'\b(sb_(?:secret|publishable)_[A-Za-z0-9_-]+|sbp_[a-fA-F0-9]{16,})\b',
  );
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9._-]+',
    caseSensitive: false,
  );
  static final RegExp _secretFieldPattern = RegExp(
    r'(password|passwd|secret|api[_-]?key|service[_-]?role|access[_-]?token|refresh[_-]?token)\s*[:=]\s*[^\s,;}"\x27]+',
    caseSensitive: false,
  );

  /// Installs or clears an external [CrashReporterSink].
  static void setCrashReporter(CrashReporterSink? sink) {
    _crashReporter = sink;
  }

  /// Installs or clears a custom console printer (e.g. Flutter's `debugPrint`
  /// wired from `main.dart`) while keeping [AppLogger] pure-Dart VM compatible.
  static void setConsolePrinter(void Function(String message)? printer) {
    _consolePrinter = printer;
  }

  /// Returns an unmodifiable snapshot of recent redacted diagnostic logs.
  static List<AppLogRecord> get recentRecords =>
      List<AppLogRecord>.unmodifiable(_ringBuffer);

  /// Redacts tokens, JWTs, Supabase keys, and credential pairs from [raw].
  static String redact(String raw) {
    if (raw.isEmpty) return raw;
    return raw
        .replaceAll(_jwtPattern, '[REDACTED_JWT]')
        .replaceAll(_supabaseKeyPattern, '[REDACTED_KEY]')
        .replaceAll(_bearerPattern, 'Bearer [REDACTED]')
        .replaceAllMapped(
          _secretFieldPattern,
          (m) => '${m.group(1)}=[REDACTED]',
        );
  }

  static Map<String, Object?>? _sanitizeContext(Map<String, Object?>? context) {
    if (context == null || context.isEmpty) return null;
    final sanitized = <String, Object?>{};
    for (final entry in context.entries) {
      final keyLower = entry.key.toLowerCase();
      if (keyLower.contains('password') ||
          keyLower.contains('secret') ||
          keyLower.contains('token') ||
          keyLower.contains('apikey') ||
          keyLower.contains('api_key') ||
          keyLower.contains('authorization')) {
        sanitized[entry.key] = '[REDACTED]';
      } else if (entry.value is String) {
        sanitized[entry.key] = redact(entry.value! as String);
      } else {
        sanitized[entry.key] = entry.value;
      }
    }
    return sanitized;
  }

  static void log(
    AppLogLevel level,
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? context,
  }) {
    final record = AppLogRecord(
      timestamp: DateTime.now().toUtc(),
      level: level,
      tag: tag,
      message: redact(message),
      error: error != null ? redact(error.toString()) : null,
      stackTrace: stackTrace != null ? redact(stackTrace.toString()) : null,
      context: _sanitizeContext(context),
    );

    _ringBuffer.addLast(record);
    while (_ringBuffer.length > _maxRingBufferEntries) {
      _ringBuffer.removeFirst();
    }

    if (!_isReleaseMode) {
      if (level == AppLogLevel.error ||
          level == AppLogLevel.fatal ||
          level == AppLogLevel.warn) {
        final formatted =
            '[${level.name.toUpperCase()}][$tag] ${record.message}'
            '${record.error != null ? ' | error=${record.error}' : ''}'
            '${record.context != null ? ' | ctx=${jsonEncode(record.context)}' : ''}';
        final printer = _consolePrinter;
        if (printer != null) {
          printer(formatted);
        } else {
          developer.log(
            formatted,
            name: tag,
            level: level == AppLogLevel.warn ? 900 : 1000,
          );
        }
      }
    }

    final reporter = _crashReporter;
    if (reporter != null) {
      reporter.recordLog(record);
      if (error != null &&
          (level == AppLogLevel.error || level == AppLogLevel.fatal)) {
        reporter.recordException(
          error,
          stackTrace,
          tag: tag,
          reason: record.message,
          fatal: level == AppLogLevel.fatal,
          context: record.context,
        );
      }
    }
  }

  static void debug(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? context,
  }) =>
      log(
        AppLogLevel.debug,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
        context: context,
      );

  static void info(
    String tag,
    String message, {
    Map<String, Object?>? context,
  }) =>
      log(AppLogLevel.info, tag, message, context: context);

  static void warn(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? context,
  }) =>
      log(
        AppLogLevel.warn,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
        context: context,
      );

  static void error(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?>? context,
  }) =>
      log(
        AppLogLevel.error,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
        context: context,
      );

  /// Records a handled non-fatal exception from a fallback/catch path so silent
  /// errors remain observable in diagnostics and crash-reporting breadcrumbs.
  static void swallowed(
    String tag,
    String contextMessage,
    Object error, [
    StackTrace? stackTrace,
    Map<String, Object?>? context,
  ]) =>
      log(
        AppLogLevel.debug,
        tag,
        contextMessage,
        error: error,
        stackTrace: stackTrace,
        context: context,
      );

  static void reportUnhandled(
    Object error,
    StackTrace? stackTrace, {
    required String tag,
    String? reason,
    bool fatal = false,
  }) {
    log(
      fatal ? AppLogLevel.fatal : AppLogLevel.error,
      tag,
      reason ?? 'Unhandled exception',
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Exports recent redacted diagnostics as newline-delimited JSON.
  static String exportDiagnosticsJsonl() =>
      _ringBuffer.map((r) => jsonEncode(r.toJson())).join('\n');

  /// Clears in-memory records and crash reporter sink in tests.
  static void clearForTesting() {
    _ringBuffer.clear();
    _crashReporter = null;
  }
}
