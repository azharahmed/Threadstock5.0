import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_logger.dart';

/// Function signature for transporting a batched JSON telemetry payload.
typedef TelemetryTransport = Future<void> Function(
  Uri endpoint,
  Map<String, String> headers,
  String jsonBody,
);

/// Production-ready, zero-dependency HTTP crash & error telemetry sink for
/// [AppLogger].
///
/// Activated opt-in via `--dart-define=TELEMETRY_ENDPOINT_URL=...` (and
/// optional `--dart-define=TELEMETRY_API_KEY=...`). When unconfigured, no
/// network traffic is emitted.
///
/// Guarantees:
/// - Only forwards already-redacted [AppLogRecord] warnings/errors/fatals and
///   unhandled exceptions; never transmits raw tokens or secrets.
/// - Bounds in-memory pending events (`maxQueueSize`) to prevent memory growth
///   during offline periods.
/// - Flushes asynchronously with a strict timeout and drops failed batches
///   without ever throwing back into UI or POS checkout paths.
class HttpTelemetrySink implements CrashReporterSink {
  HttpTelemetrySink({
    required this.endpoint,
    this.apiKey,
    this.appVersion = '1.0.0+2',
    this.environment = 'production',
    this.maxQueueSize = 50,
    this.flushBatchSize = 10,
    this.requestTimeout = const Duration(seconds: 5),
    TelemetryTransport? transport,
  }) : _transport = transport ?? _defaultHttpTransport;

  final Uri endpoint;
  final String? apiKey;
  final String appVersion;
  final String environment;
  final int maxQueueSize;
  final int flushBatchSize;
  final Duration requestTimeout;
  final TelemetryTransport _transport;

  final List<Map<String, Object?>> _queue = <Map<String, Object?>>[];
  bool _isFlushing = false;
  int _droppedBatchCount = 0;

  /// Creates an [HttpTelemetrySink] from compile-time `--dart-define` values,
  /// returning `null` when `TELEMETRY_ENDPOINT_URL` is unset or invalid.
  static HttpTelemetrySink? fromEnvironment({
    String endpointUrl = const String.fromEnvironment('TELEMETRY_ENDPOINT_URL'),
    String apiKey = const String.fromEnvironment('TELEMETRY_API_KEY'),
    String environment = const String.fromEnvironment(
      'TELEMETRY_ENV',
      defaultValue: 'production',
    ),
    TelemetryTransport? transport,
  }) {
    final trimmed = endpointUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'https' || uri.scheme == 'http') ||
        uri.host.isEmpty) {
      return null;
    }
    return HttpTelemetrySink(
      endpoint: uri,
      apiKey: apiKey.trim().isEmpty ? null : apiKey.trim(),
      environment: environment.trim().isEmpty ? 'production' : environment.trim(),
      transport: transport,
    );
  }

  int get pendingCount => _queue.length;
  int get droppedBatchCount => _droppedBatchCount;

  @override
  void recordLog(AppLogRecord record) {
    if (record.level != AppLogLevel.warn &&
        record.level != AppLogLevel.error &&
        record.level != AppLogLevel.fatal) {
      return;
    }
    _enqueue(<String, Object?>{
      'kind': 'log',
      ...record.toJson(),
    });
    if (record.level == AppLogLevel.fatal || _queue.length >= flushBatchSize) {
      unawaited(flush());
    }
  }

  @override
  void recordException(
    Object error,
    StackTrace? stackTrace, {
    required String tag,
    String? reason,
    bool fatal = false,
    Map<String, Object?>? context,
  }) {
    _enqueue(<String, Object?>{
      'kind': 'exception',
      'ts': DateTime.now().toUtc().toIso8601String(),
      'tag': tag,
      'fatal': fatal,
      'reason': reason != null ? AppLogger.redact(reason) : null,
      'error': AppLogger.redact(error.toString()),
      if (stackTrace != null) 'stack': AppLogger.redact(stackTrace.toString()),
      if (context != null && context.isNotEmpty) 'ctx': context,
    });
    unawaited(flush());
  }

  void _enqueue(Map<String, Object?> event) {
    _queue.add(event);
    while (_queue.length > maxQueueSize) {
      _queue.removeAt(0);
    }
  }

  /// Flushes queued telemetry events to [endpoint]. Never throws.
  Future<void> flush() async {
    if (_isFlushing || _queue.isEmpty) return;
    _isFlushing = true;
    final batch = List<Map<String, Object?>>.from(_queue);
    _queue.clear();

    try {
      final headers = <String, String>{
        'content-type': 'application/json',
        if (apiKey != null && apiKey!.isNotEmpty)
          'x-telemetry-key': apiKey!,
      };
      final body = jsonEncode(<String, Object?>{
        'service': 'threadstock',
        'version': appVersion,
        'env': environment,
        'platform': Platform.operatingSystem,
        'sent_at': DateTime.now().toUtc().toIso8601String(),
        'events': batch,
      });
      await _transport(endpoint, headers, body).timeout(requestTimeout);
    } catch (_) {
      // Telemetry transport errors are counted and dropped without cascading.
      _droppedBatchCount++;
    } finally {
      _isFlushing = false;
    }
  }

  static Future<void> _defaultHttpTransport(
    Uri endpoint,
    Map<String, String> headers,
    String jsonBody,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.postUrl(endpoint);
      headers.forEach((k, v) => request.headers.set(k, v));
      request.write(jsonBody);
      final response = await request.close();
      await response.drain<void>();
    } finally {
      client.close(force: true);
    }
  }
}
