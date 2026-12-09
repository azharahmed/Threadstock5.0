import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class _RecordingCrashReporter implements CrashReporterSink {
  final List<AppLogRecord> logs = [];
  final List<Map<String, Object?>> exceptions = [];

  @override
  void recordLog(AppLogRecord record) => logs.add(record);

  @override
  void recordException(
    Object error,
    StackTrace? stackTrace, {
    required String tag,
    String? reason,
    bool fatal = false,
    Map<String, Object?>? context,
  }) {
    exceptions.add({
      'error': error,
      'tag': tag,
      'reason': reason,
      'fatal': fatal,
      'context': context,
    });
  }
}

void main() {
  setUp(AppLogger.clearForTesting);
  tearDown(AppLogger.clearForTesting);

  group('AppLogger structured logging & redaction', () {
    test('redacts JWTs, Supabase keys, Bearer headers, and secret fields', () {
      const fakeJwt =
          'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYXV0aGVudGljYXRlZCJ9.signature123456';
      const fakeKey = 'sb_secret_abcdefghijklmnop1234';
      const fakeBearer = 'Bearer tok_live_9876543210';

      final sanitized = AppLogger.redact(
        'Failed with $fakeJwt key=$fakeKey header=$fakeBearer password=mySecretValue123',
      );

      expect(sanitized, isNot(contains(fakeJwt)));
      expect(sanitized, isNot(contains(fakeKey)));
      expect(sanitized, isNot(contains('tok_live_9876543210')));
      expect(sanitized, isNot(contains('mySecretValue123')));
      expect(sanitized, contains('[REDACTED_JWT]'));
      expect(sanitized, contains('[REDACTED_KEY]'));
      expect(sanitized, contains('Bearer [REDACTED]'));
      expect(sanitized, contains('password=[REDACTED]'));
    });

    test('redacts sensitive context keys and forwards errors to CrashReporterSink', () {
      final sink = _RecordingCrashReporter();
      AppLogger.setCrashReporter(sink);

      AppLogger.error(
        'SalesRepository',
        'Checkout failed',
        error: StateError('Bearer secret_token_value'),
        stackTrace: StackTrace.current,
        context: {
          'business_id': 'biz-123',
          'authorization': 'Bearer should_never_appear',
          'api_key': 'raw-key',
        },
      );

      expect(AppLogger.recentRecords, hasLength(1));
      final rec = AppLogger.recentRecords.single;
      expect(rec.error, contains('Bearer [REDACTED]'));
      expect(rec.context?['business_id'], 'biz-123');
      expect(rec.context?['authorization'], '[REDACTED]');
      expect(rec.context?['api_key'], '[REDACTED]');

      expect(sink.logs, hasLength(1));
      expect(sink.exceptions, hasLength(1));
      expect(sink.exceptions.single['tag'], 'SalesRepository');
      expect(sink.exceptions.single['fatal'], isFalse);
    });

    test('caps ring buffer at 250 entries and exports JSONL diagnostics', () {
      for (var i = 0; i < 300; i++) {
        AppLogger.swallowed('TestTag', 'entry $i', Exception('err $i'));
      }

      expect(AppLogger.recentRecords.length, 250);
      expect(AppLogger.recentRecords.first.message, 'entry 50');
      expect(AppLogger.recentRecords.last.message, 'entry 299');

      final jsonl = AppLogger.exportDiagnosticsJsonl().split('\n');
      expect(jsonl.length, 250);
      expect(jsonl.last, contains('"tag":"TestTag"'));
    });

    test('guard: lib/ contains zero empty silent catch blocks', () {
      final emptyCatchPattern = RegExp(
        r'catch\s*\([^)]*\)\s*\{\s*(?://[^\n]*\n\s*)*\}',
        multiLine: true,
      );
      final offending = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final content = entity.readAsStringSync();
          if (emptyCatchPattern.hasMatch(content)) {
            offending.add(entity.path);
          }
        }
      }
      expect(
        offending,
        isEmpty,
        reason: 'Empty silent catch blocks found in: ${offending.join(', ')}',
      );
    });

    test('guard: every lib/ file creating TextEditingController disposes controllers', () {
      final createPattern = RegExp(r'TextEditingController\(');
      final disposePattern = RegExp(r'\.dispose\b');
      final offending = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final content = entity.readAsStringSync();
          if (createPattern.hasMatch(content) && !disposePattern.hasMatch(content)) {
            offending.add(entity.path);
          }
        }
      }
      expect(
        offending,
        isEmpty,
        reason: 'Files creating TextEditingController without dispose: ${offending.join(', ')}',
      );
    });

    test(
      'guard: zero direct debugPrint() calls in lib/ outside AppLogger',
      () {
        final debugPrintPattern = RegExp(r'\bdebugPrint\s*\(');
        final offending = <String>[];
        for (final entity in Directory('lib').listSync(recursive: true)) {
          if (entity is File && entity.path.endsWith('.dart')) {
            final normalized = entity.path.replaceAll('\\', '/');
            if (normalized.endsWith('lib/core/logging/app_logger.dart')) {
              continue;
            }
            if (debugPrintPattern.hasMatch(entity.readAsStringSync())) {
              offending.add(normalized);
            }
          }
        }
        expect(
          offending,
          isEmpty,
          reason:
              'Unstructured debugPrint() calls bypass AppLogger redaction/release gating in: ${offending.join(', ')}',
        );
      },
    );

    test(
      'guard: pubspec.yaml removes misaligned google_maps_flutter and placeholder description',
      () {
        final pubspec = File('pubspec.yaml').readAsStringSync();
        expect(pubspec, isNot(contains('google_maps_flutter')));
        expect(pubspec, isNot(contains('A new Flutter project.')));
      },
    );
  });
}
