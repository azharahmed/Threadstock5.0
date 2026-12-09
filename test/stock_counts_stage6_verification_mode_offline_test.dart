// ignore_for_file: depend_on_referenced_packages

// test/stock_counts_stage6_verification_mode_offline_test.dart
//
// Module 08 Stage 6: StockCountRepository Verification Guard Offline Tests
//
// Verifies:
// 1. Process lock irreversibility via AppEnvironment.activateVerificationProcessLock().
// 2. All four mutation methods (startStockCount, submitStockCount, completeStockCount, cancelStockCount)
//    fail-closed before business resolution, payload construction, or network dispatch.
// 3. Zero downstream HTTP requests are dispatched on mutation attempts.
// 4. Read methods (getStockCounts, getStockCountById, getStockCountLines) remain fully available.
//
// NOTE: Run this file in its own isolated test process so the irreversible process lock
// cannot contaminate normal-mode regression test suites.

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final recordedRequests = <http.BaseRequest>[];
  late http.Client mockInnerClient;
  late SupabaseClient supabase;
  late StockCountRepository repository;

  const testBizId = '00000000-0000-0000-0000-000000000001';
  const testLocId = '11111111-1111-1111-1111-111111111111';
  const testCountId = '22222222-2222-2222-2222-222222222222';
  const testVariantId = '33333333-3333-3333-3333-333333333333';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    recordedRequests.clear();

    mockInnerClient = MockClient((request) async {
      recordedRequests.add(request);
      final urlStr = request.url.toString();

      // Read stock_counts list or single
      if (urlStr.contains('/rest/v1/stock_counts')) {
        final mockCounts = [
          {
            'id': testCountId,
            'business_id': testBizId,
            'location_id': testLocId,
            'count_number': 'SC-2026-0001',
            'count_type': 'full',
            'status': 'in_progress',
            'notes': 'Test active count',
            'started_by': 'user-1',
            'started_at': '2026-10-25T10:00:00Z',
            'submitted_by': null,
            'submitted_at': null,
            'completed_by': null,
            'completed_at': null,
            'cancelled_by': null,
            'cancelled_at': null,
            'created_at': '2026-10-25T10:00:00Z',
            'updated_at': '2026-10-25T10:00:00Z',
            'stock_locations': {'name': 'Flagship Store'},
          }
        ];

        final isSingleObject = request.headers['accept']?.contains('application/vnd.pgrst.object+json') ?? false;
        if (isSingleObject) {
          return http.Response(
            jsonEncode(mockCounts.first),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
            request: request,
          );
        }

        return http.Response(
          jsonEncode(mockCounts),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }

      // Read stock_count_lines
      if (urlStr.contains('/rest/v1/stock_count_lines')) {
        final mockLines = [
          {
            'id': 'line-001',
            'business_id': testBizId,
            'count_id': testCountId,
            'variant_id': testVariantId,
            'expected_qty': 10,
            'counted_qty': 10,
            'reconciled_qty': null,
            'discrepancy': 0,
            'reason': null,
            'status': 'counted',
            'counted_by': 'user-1',
            'counted_at': '2026-10-25T10:05:00Z',
            'created_at': '2026-10-25T10:00:00Z',
            'updated_at': '2026-10-25T10:05:00Z',
            'product_variants': {
              'sku': 'CKC-CRM-M',
              'barcode': '1234567890123',
              'products': {'name': 'Cashmere Knit Cardigan'},
            },
          }
        ];

        return http.Response(
          jsonEncode(mockLines),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }

      return http.Response(
        jsonEncode({'error': 'Unexpected endpoint: $urlStr'}),
        404,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
    });

    supabase = SupabaseClient(
      'http://127.0.0.1:55321',
      'sb_publishable_mock_test_key_for_offline_validation',
      httpClient: mockInnerClient,
    );
    repository = StockCountRepository(client: supabase);
  });

  group('Module 08 Stage 6: StockCountRepository Verification Guard Tests', () {
    test('1. AppEnvironment verification process lock is irreversible once activated', () {
      expect(AppEnvironment.isVerificationProcessLocked, isFalse);
      expect(AppEnvironment.isVerificationMode, isFalse);
      expect(StockCountRepository.isVerificationModeActive, isFalse);

      // Engage authoritative irreversible verification process lock
      AppEnvironment.activateVerificationProcessLock();

      expect(AppEnvironment.isVerificationProcessLocked, isTrue);
      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      // Attempting to disable verification mode must fail closed
      expect(
        () => AppEnvironment.setVerificationModeForTesting(false),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Cannot disable verification mode: process lock is active and irreversible.'),
          ),
        ),
      );

      // State remains strictly locked
      expect(AppEnvironment.isVerificationProcessLocked, isTrue);
      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(StockCountRepository.isVerificationModeActive, isTrue);
    });

    test('2. startStockCount is blocked before business resolution or network dispatch', () async {
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      await expectLater(
        () => repository.startStockCount(
          locationId: testLocId,
          countType: 'full',
          notes: 'Attempted live start during verification',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('READ-ONLY VERIFICATION GUARD: Stock count mutation "start_stock_count" is strictly prohibited'),
          ),
        ),
      );

      expect(recordedRequests, isEmpty,
          reason: 'Zero downstream HTTP requests must be sent when startStockCount is blocked.');
    });

    test('3. submitStockCount is blocked before payload work or network dispatch', () async {
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      await expectLater(
        () => repository.submitStockCount(
          countId: testCountId,
          lines: [
            {'variant_id': testVariantId, 'counted_qty': 12}
          ],
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('READ-ONLY VERIFICATION GUARD: Stock count mutation "submit_stock_count" is strictly prohibited'),
          ),
        ),
      );

      expect(recordedRequests, isEmpty,
          reason: 'Zero downstream HTTP requests must be sent when submitStockCount is blocked.');
    });

    test('4. completeStockCount is blocked before payload work or network dispatch', () async {
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      await expectLater(
        () => repository.completeStockCount(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': testVariantId, 'reconciled_qty': 12}
          ],
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('READ-ONLY VERIFICATION GUARD: Stock count mutation "complete_stock_count" is strictly prohibited'),
          ),
        ),
      );

      expect(recordedRequests, isEmpty,
          reason: 'Zero downstream HTTP requests must be sent when completeStockCount is blocked.');
    });

    test('5. cancelStockCount is blocked before payload work or network dispatch', () async {
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      await expectLater(
        () => repository.cancelStockCount(
          countId: testCountId,
          reason: 'Attempted cancel during verification',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('READ-ONLY VERIFICATION GUARD: Stock count mutation "cancel_stock_count" is strictly prohibited'),
          ),
        ),
      );

      expect(recordedRequests, isEmpty,
          reason: 'Zero downstream HTTP requests must be sent when cancelStockCount is blocked.');
    });

    test('6. Read methods remain fully available through mocked transport while locked', () async {
      expect(StockCountRepository.isVerificationModeActive, isTrue);

      // 1. getStockCounts
      final counts = await repository.getStockCounts(
        businessId: testBizId,
        locationId: testLocId,
      );
      expect(counts, isNotEmpty);
      expect(counts.first.id, equals(testCountId));
      expect(counts.first.countNumber, equals('SC-2026-0001'));
      expect(counts.first.status, equals('in_progress'));

      // 2. getStockCountById
      final single = await repository.getStockCountById(
        countId: testCountId,
        businessId: testBizId,
      );
      expect(single, isNotNull);
      expect(single!.id, equals(testCountId));
      expect(single.countNumber, equals('SC-2026-0001'));

      // 3. getStockCountLines
      final lines = await repository.getStockCountLines(countId: testCountId);
      expect(lines, isNotEmpty);
      expect(lines.first.countId, equals(testCountId));
      expect(lines.first.variantId, equals(testVariantId));
      expect(lines.first.sku, equals('CKC-CRM-M'));
      expect(lines.first.productName, equals('Cashmere Knit Cardigan'));

      // Confirm all requests made were pure GET queries
      expect(recordedRequests, isNotEmpty);
      for (final req in recordedRequests) {
        expect(req.method, equals('GET'),
            reason: 'Only read-only GET requests are permitted.');
      }
    });
  });
}
