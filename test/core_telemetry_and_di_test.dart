import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/logging/http_telemetry_sink.dart';
import 'package:threadstock/core/logging/rpc_telemetry.dart';
import 'package:threadstock/core/providers/app_providers.dart';

void main() {
  setUp(() {
    AppLogger.clearForTesting();
    RpcTelemetry.instance.clearForTesting();
  });

  tearDown(() {
    AppLogger.clearForTesting();
    RpcTelemetry.instance.clearForTesting();
  });

  group('HttpTelemetrySink (External Crash & Error Reporting)', () {
    test('fromEnvironment returns null when unconfigured or invalid', () {
      expect(HttpTelemetrySink.fromEnvironment(endpointUrl: ''), isNull);
      expect(HttpTelemetrySink.fromEnvironment(endpointUrl: 'ftp://bad'), isNull);
      expect(HttpTelemetrySink.fromEnvironment(endpointUrl: 'not-a-url'), isNull);

      final sink = HttpTelemetrySink.fromEnvironment(
        endpointUrl: 'https://telemetry.threadstock.test/v1/ingest',
        apiKey: 'telemetry-ingest-key',
      );
      expect(sink, isNotNull);
      expect(sink!.endpoint.host, 'telemetry.threadstock.test');
      expect(sink.apiKey, 'telemetry-ingest-key');
    });

    test('forwards redacted warn/error/exception payloads and ignores debug/info', () async {
      final sentBodies = <Map<String, dynamic>>[];
      final sentHeaders = <Map<String, String>>[];

      final sink = HttpTelemetrySink(
        endpoint: Uri.parse('https://telemetry.threadstock.test/v1/events'),
        apiKey: 'ingest-token-test',
        flushBatchSize: 50,
        transport: (uri, headers, body) async {
          sentHeaders.add(headers);
          sentBodies.add(jsonDecode(body) as Map<String, dynamic>);
        },
      );
      AppLogger.setCrashReporter(sink);

      AppLogger.debug('Test', 'debug ignored');
      AppLogger.info('Test', 'info ignored');
      expect(sink.pendingCount, 0);

      AppLogger.warn('Inventory', 'retryable hiccup');
      expect(sink.pendingCount, 1);

      AppLogger.error(
        'Checkout',
        'failed with Bearer secret_token_abc',
        error: StateError('password=topsecret123'),
      );

      // recordException triggers async flush; wait for microtasks
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sink.flush();

      expect(sentBodies, isNotEmpty);
      expect(sentHeaders.first['x-telemetry-key'], 'ingest-token-test');
      final rawJson = jsonEncode(sentBodies);
      expect(rawJson, isNot(contains('secret_token_abc')));
      expect(rawJson, isNot(contains('topsecret123')));
      expect(rawJson, contains('[REDACTED]'));
    });

    test('bounds queue size and swallows transport failures safely', () async {
      final sink = HttpTelemetrySink(
        endpoint: Uri.parse('https://telemetry.threadstock.test/v1/events'),
        maxQueueSize: 5,
        flushBatchSize: 100,
        transport: (_, _, _) async => throw StateError('network down'),
      );

      for (var i = 0; i < 12; i++) {
        sink.recordLog(
          AppLogRecord(
            timestamp: DateTime.now().toUtc(),
            level: AppLogLevel.warn,
            tag: 'Burst',
            message: 'msg-$i',
          ),
        );
      }
      expect(sink.pendingCount, 5);

      // Must never throw even when transport fails
      await expectLater(sink.flush(), completes);
      expect(sink.pendingCount, 0);
      expect(sink.droppedBatchCount, 1);
    });
  });

  group('RpcTelemetry (Latency & Error Rate Tracking)', () {
    test('tracks successes, failures, p95/max latency, and slow RPC warnings', () async {
      final telemetry = RpcTelemetry(maxSamples: 10, slowThresholdMs: 500);

      final result = await telemetry.track('complete_sale', () async => 'ok');
      expect(result, 'ok');

      await expectLater(
        telemetry.track('complete_sale', () async => throw StateError('boom')),
        throwsStateError,
      );

      telemetry.record(rpcName: 'get_sales_overview_metrics', durationMs: 120, succeeded: true);
      telemetry.record(rpcName: 'get_sales_overview_metrics', durationMs: 240, succeeded: true);
      telemetry.record(rpcName: 'get_sales_overview_metrics', durationMs: 900, succeeded: true);

      final summaries = telemetry.summarize();
      expect(summaries, hasLength(2));
      // Sorted by p95 desc: get_sales_overview_metrics first
      final slowSummary = summaries.first;
      expect(slowSummary.rpcName, 'get_sales_overview_metrics');
      expect(slowSummary.count, 3);
      expect(slowSummary.errorCount, 0);
      expect(slowSummary.maxMs, 900);
      expect(slowSummary.p95Ms, 900);

      final saleSummary = summaries.last;
      expect(saleSummary.rpcName, 'complete_sale');
      expect(saleSummary.count, 2);
      expect(saleSummary.errorCount, 1);

      // Slow RPC > 500ms logged a warning to AppLogger
      expect(
        AppLogger.recentRecords.any(
          (r) =>
              r.tag == 'RpcTelemetry' &&
              r.level == AppLogLevel.warn &&
              r.message.contains('get_sales_overview_metrics'),
        ),
        isTrue,
      );

      final exported = jsonDecode(telemetry.exportSummaryJson()) as List<dynamic>;
      expect(exported, hasLength(2));
    });
  });

  group('Expanded Riverpod DI Providers (app_providers.dart)', () {
    test('resolves all core feature repositories and services cleanly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(authServiceProvider), isNotNull);
      expect(container.read(authorizationServiceProvider), isNotNull);
      expect(container.read(realtimeSyncServiceProvider), isNotNull);
      expect(container.read(signedMediaUrlServiceProvider), isNotNull);
      expect(container.read(userSessionServiceProvider), isNotNull);
      expect(container.read(salesRepositoryProvider), isNotNull);
      expect(container.read(inventoryRepositoryProvider), isNotNull);
      expect(container.read(productRepositoryProvider), isNotNull);
      expect(container.read(locationRepositoryProvider), isNotNull);
      expect(container.read(transfersRepositoryProvider), isNotNull);
      expect(container.read(insightsRepositoryProvider), isNotNull);
      expect(container.read(stockAgeingRepositoryProvider), isNotNull);
      expect(container.read(purchasingRepositoryProvider), isNotNull);
      expect(container.read(businessProfileRepositoryProvider), isNotNull);
      expect(container.read(automationRepositoryProvider), isNotNull);
      expect(container.read(demandForecastRepositoryProvider), isNotNull);
      expect(container.read(catalogSearchRepositoryProvider), isNotNull);
      expect(container.read(rpcTelemetryProvider), isNotNull);
      expect(container.read(terminalSessionLockServiceProvider), isNotNull);
    });
  });
}
