import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/presentation/widgets/held_sales_view.dart';

void main() {
  const testBusinessId = '00000000-0000-0000-0000-000000000001';

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.retryBackoffBaseDelay = Duration.zero; // Fast test execution
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
  });

  group('Held Sales Network Stabilization & RPC Contract', () {
    test('1. Successful 0 held sales: sets count to 0 with success status', () async {
      final repo = SalesRepository.instance;
      final sales = await repo.listHeldSales(businessId: testBusinessId);

      expect(sales, isEmpty);
      expect(HeldSalesCount.instance.count, equals(0));
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.success));
      expect(HeldSalesCount.instance.isStale, isFalse);
      expect(HeldSalesCount.instance.lastError, isNull);
    });

    test('2. Successful non-empty held sales: returns sales and sets count', () async {
      final repo = SalesRepository.instance;
      await repo.holdSale(
        businessId: testBusinessId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        currencyCode: 'INR',
        items: [
          {
            'product_name_snapshot': 'Silk Kurta',
            'sku_snapshot': 'SKU-KURTA-001',
            'quantity': 1,
            'unit_price_minor': 10000,
            'line_total_minor': 10000,
          },
        ],
      );

      final sales = await repo.listHeldSales(businessId: testBusinessId);
      expect(sales.length, equals(1));
      expect(HeldSalesCount.instance.count, equals(1));
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.success));
      expect(HeldSalesCount.instance.isStale, isFalse);
    });

    test('3. SocketException / semaphore timeout: does NOT convert to 0 held sales', () async {
      final repo = SalesRepository.instance;
      SalesRepository.forceNetworkTimeoutForTesting = true;

      try {
        await repo.listHeldSales(businessId: testBusinessId);
        fail('Expected HeldSalesFetchException to be thrown');
      } on HeldSalesFetchException catch (e) {
        expect(e.isNetworkError, isTrue);
        expect(e.originalError, isA<SocketException>());
        expect(
          e.message,
          contains('The semaphore timeout period has expired (OS Error errno = 121)'),
        );
      }

      // Must NOT report 0 authoritatively as empty data
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.networkError));
      expect(HeldSalesCount.instance.isStale, isTrue);
      expect(HeldSalesCount.instance.isNetworkError, isTrue);
      expect(HeldSalesCount.instance.lastError, isNotNull);
    });

    test('4. Transient failure on first attempt: bounded retry succeeds on attempt 2', () async {
      final repo = SalesRepository.instance;
      await repo.holdSale(
        businessId: testBusinessId,
        subtotal: 150,
        discount: 0,
        tax: 0,
        total: 150,
        currencyCode: 'INR',
        items: [
          {
            'product_name_snapshot': 'Cotton Shirt',
            'sku_snapshot': 'SKU-SHIRT-001',
            'quantity': 1,
            'unit_price_minor': 15000,
            'line_total_minor': 15000,
          },
        ],
      );

      // Force 1 transient failure: attempt 1 will fail, attempt 2 will succeed
      SalesRepository.forceTransientFailuresCount = 1;
      SalesRepository.resetDevCounters();

      final sales = await repo.listHeldSales(businessId: testBusinessId);

      expect(sales.length, equals(1));
      expect(SalesRepository.devListHeldSalesRetryCount, equals(1));
      expect(SalesRepository.devListHeldSalesCompletedCount, equals(1));
      expect(SalesRepository.devListHeldSalesFailedCount, equals(0));
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.success));
      expect(HeldSalesCount.instance.isStale, isFalse);
    });

    test('5. All bounded retries fail: stops after 3 attempts without infinite loop', () async {
      final repo = SalesRepository.instance;
      // Force 5 transient failures (exceeds max retries of 2, total 3 attempts)
      SalesRepository.forceTransientFailuresCount = 5;
      SalesRepository.resetDevCounters();

      try {
        await repo.listHeldSales(businessId: testBusinessId);
        fail('Expected HeldSalesFetchException');
      } on HeldSalesFetchException catch (e) {
        expect(e.isNetworkError, isTrue);
      }

      // Exactly 2 retries (total 3 attempts: attempt 1 + retry 1 + retry 2)
      expect(SalesRepository.devListHeldSalesRetryCount, equals(2));
      expect(SalesRepository.devListHeldSalesFailedCount, equals(1));
      expect(SalesRepository.devListHeldSalesCompletedCount, equals(0));
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.networkError));
    });

    test('6. Concurrent callers: coalesced into exactly one in-flight request', () async {
      final repo = SalesRepository.instance;
      SalesRepository.resetDevCounters();

      // Launch 5 simultaneous requests for the same businessId
      final results = await Future.wait([
        repo.listHeldSales(businessId: testBusinessId),
        repo.listHeldSales(businessId: testBusinessId),
        repo.listHeldSales(businessId: testBusinessId),
        repo.listHeldSales(businessId: testBusinessId),
        repo.listHeldSales(businessId: testBusinessId),
      ]);

      // Exactly 1 network/backend request started and completed
      expect(SalesRepository.devListHeldSalesStartedCount, equals(1));
      expect(SalesRepository.devListHeldSalesCompletedCount, equals(1));
      expect(SalesRepository.devListHeldSalesInFlightCount, equals(0));

      for (final res in results) {
        expect(res, equals(results.first));
      }
    });

    test('7. Stale successful value preserved during temporary network failure', () async {
      final repo = SalesRepository.instance;

      // Initial successful fetch
      await repo.holdSale(
        businessId: testBusinessId,
        subtotal: 200,
        discount: 0,
        tax: 0,
        total: 200,
        currencyCode: 'INR',
        items: [
          {
            'product_name_snapshot': 'Designer Blazer',
            'sku_snapshot': 'SKU-BLAZER-001',
            'quantity': 1,
            'unit_price_minor': 20000,
            'line_total_minor': 20000,
          },
        ],
      );

      final initialSales = await repo.listHeldSales(businessId: testBusinessId);
      expect(initialSales.length, equals(1));
      expect(HeldSalesCount.instance.count, equals(1));

      // Second fetch encounters network timeout
      SalesRepository.forceNetworkTimeoutForTesting = true;

      try {
        await repo.listHeldSales(businessId: testBusinessId);
        fail('Expected network exception');
      } on HeldSalesFetchException catch (e) {
        expect(e.isNetworkError, isTrue);
        // Stale sales preserved in exception
        expect(e.staleSales, isNotNull);
        expect(e.staleSales!.length, equals(1));
        expect(e.staleSales!.first.id, equals(initialSales.first.id));
      }

      // Count preserved in HeldSalesCount, marked stale
      expect(HeldSalesCount.instance.count, equals(1));
      expect(HeldSalesCount.instance.isStale, isTrue);
      expect(HeldSalesCount.instance.status, equals(HeldSalesStatus.networkError));

      // countHeldSales returns stale count, not 0
      final count = await repo.countHeldSales(businessId: testBusinessId);
      expect(count, equals(1));
    });

    test('8. countHeldSales preserves fallback count on network failure', () async {
      final repo = SalesRepository.instance;
      HeldSalesCount.instance.setCount(3);

      SalesRepository.forceNetworkTimeoutForTesting = true;
      final count = await repo.countHeldSales(businessId: testBusinessId);

      // Should return 3, not 0!
      expect(count, equals(3));
    });
  });

  group('HeldSalesView UI Resilience & Manual Retry', () {
    testWidgets('Shows network error state with Retry button and recovers upon retry', (tester) async {
      final repo = SalesRepository.instance;
      await repo.holdSale(
        businessId: testBusinessId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        currencyCode: 'INR',
        items: [
          {
            'product_name_snapshot': 'Linen Trousers',
            'sku_snapshot': 'SKU-TROUSERS-001',
            'quantity': 1,
            'unit_price_minor': 10000,
            'line_total_minor': 10000,
          },
        ],
      );

      // Simulate initial network failure
      SalesRepository.forceNetworkTimeoutForTesting = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HeldSalesView(),
          ),
        ),
      );

      // Settle async load
      await tester.pumpAndSettle();

      // Verify network error state is displayed with Retry button
      expect(find.text('Network Connection Timeout'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No held sales'), findsNothing);

      // Now simulate network connectivity restored
      SalesRepository.forceNetworkTimeoutForTesting = false;

      // Tap manual Retry button
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pumpAndSettle();

      // UI should recover and show the held sale card
      expect(find.text('Network Connection Timeout'), findsNothing);
      expect(find.text('Walk-in'), findsOneWidget);
      expect(find.text('1 item · ₹100.00'), findsOneWidget);
    });

    testWidgets('Shows stale warning banner when network fails with cached data', (tester) async {
      final repo = SalesRepository.instance;
      await repo.holdSale(
        businessId: testBusinessId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        currencyCode: 'INR',
        items: [
          {
            'product_name_snapshot': 'Silk Scarf',
            'sku_snapshot': 'SKU-SCARF-001',
            'quantity': 1,
            'unit_price_minor': 10000,
            'line_total_minor': 10000,
          },
        ],
      );

      // First successful load caches data
      await repo.listHeldSales(businessId: testBusinessId);

      // Now network fails
      SalesRepository.forceNetworkTimeoutForTesting = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HeldSalesView(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Should show stale warning banner AND the stale items
      expect(
        find.text('Connection issue: Showing saved held sales (stale).'),
        findsOneWidget,
      );
      expect(find.text('Walk-in'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
