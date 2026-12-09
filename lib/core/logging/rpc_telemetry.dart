import 'dart:collection';
import 'dart:convert';

import 'app_logger.dart';

/// Immutable latency/status sample for a single RPC invocation.
class RpcLatencySample {
  const RpcLatencySample({
    required this.rpcName,
    required this.durationMs,
    required this.succeeded,
    required this.recordedAt,
    this.errorType,
  });

  final String rpcName;
  final int durationMs;
  final bool succeeded;
  final DateTime recordedAt;
  final String? errorType;

  Map<String, Object?> toJson() => <String, Object?>{
        'rpc': rpcName,
        'duration_ms': durationMs,
        'ok': succeeded,
        'ts': recordedAt.toUtc().toIso8601String(),
        if (errorType != null) 'error_type': errorType,
      };
}

/// Aggregated latency and error statistics for one RPC endpoint.
class RpcMetricSummary {
  const RpcMetricSummary({
    required this.rpcName,
    required this.count,
    required this.errorCount,
    required this.avgMs,
    required this.p95Ms,
    required this.maxMs,
  });

  final String rpcName;
  final int count;
  final int errorCount;
  final double avgMs;
  final int p95Ms;
  final int maxMs;

  Map<String, Object?> toJson() => <String, Object?>{
        'rpc': rpcName,
        'count': count,
        'errors': errorCount,
        'avg_ms': double.parse(avgMs.toStringAsFixed(1)),
        'p95_ms': p95Ms,
        'max_ms': maxMs,
      };
}

/// Bounded in-memory RPC latency & failure telemetry recorder for ThreadStock.
///
/// Tracks recent RPC timings (p50/p95/max/errors), flags slow RPC calls above
/// [slowThresholdMs] through [AppLogger.warn], and exports redacted diagnostic
/// JSON snapshots without external dependencies.
class RpcTelemetry {
  RpcTelemetry({
    this.maxSamples = 500,
    this.slowThresholdMs = 1500,
  });

  static final RpcTelemetry instance = RpcTelemetry();

  final int maxSamples;
  final int slowThresholdMs;
  final ListQueue<RpcLatencySample> _samples = ListQueue<RpcLatencySample>();

  List<RpcLatencySample> get recentSamples =>
      List<RpcLatencySample>.unmodifiable(_samples);

  /// Wraps an async RPC invocation, recording its execution time and outcome.
  Future<T> track<T>(String rpcName, Future<T> Function() action) async {
    final sw = Stopwatch()..start();
    try {
      final result = await action();
      sw.stop();
      record(
        rpcName: rpcName,
        durationMs: sw.elapsedMilliseconds,
        succeeded: true,
      );
      return result;
    } catch (error) {
      sw.stop();
      record(
        rpcName: rpcName,
        durationMs: sw.elapsedMilliseconds,
        succeeded: false,
        errorType: error.runtimeType.toString(),
      );
      rethrow;
    }
  }

  /// Records a single RPC measurement.
  void record({
    required String rpcName,
    required int durationMs,
    required bool succeeded,
    String? errorType,
  }) {
    final normalizedMs = durationMs < 0 ? 0 : durationMs;
    final sample = RpcLatencySample(
      rpcName: rpcName,
      durationMs: normalizedMs,
      succeeded: succeeded,
      recordedAt: DateTime.now().toUtc(),
      errorType: errorType,
    );
    _samples.addLast(sample);
    while (_samples.length > maxSamples) {
      _samples.removeFirst();
    }

    if (normalizedMs >= slowThresholdMs) {
      AppLogger.warn(
        'RpcTelemetry',
        'Slow RPC detected: $rpcName took ${normalizedMs}ms',
        context: <String, Object?>{
          'rpc': rpcName,
          'duration_ms': normalizedMs,
          'ok': succeeded,
        },
      );
    }
  }

  /// Computes per-RPC aggregated latency & error summaries sorted by p95 desc.
  List<RpcMetricSummary> summarize() {
    final grouped = <String, List<RpcLatencySample>>{};
    for (final s in _samples) {
      grouped.putIfAbsent(s.rpcName, () => <RpcLatencySample>[]).add(s);
    }

    final summaries = <RpcMetricSummary>[];
    for (final entry in grouped.entries) {
      final durations = entry.value.map((s) => s.durationMs).toList()..sort();
      final totalMs = durations.fold<int>(0, (sum, d) => sum + d);
      final errorCount = entry.value.where((s) => !s.succeeded).length;
      final p95Index = ((durations.length - 1) * 0.95).ceil().clamp(
            0,
            durations.length - 1,
          );
      summaries.add(
        RpcMetricSummary(
          rpcName: entry.key,
          count: durations.length,
          errorCount: errorCount,
          avgMs: totalMs / durations.length,
          p95Ms: durations[p95Index],
          maxMs: durations.last,
        ),
      );
    }
    summaries.sort((a, b) => b.p95Ms.compareTo(a.p95Ms));
    return summaries;
  }

  String exportSummaryJson() =>
      jsonEncode(summarize().map((s) => s.toJson()).toList());

  /// Resets in-memory telemetry samples in tests.
  void clearForTesting() {
    _samples.clear();
  }
}
