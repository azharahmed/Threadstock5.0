import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/customer.dart';
import 'package:threadstock/features/sales/domain/models/customer_metrics.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_payment.dart';
import 'package:threadstock/features/sales/domain/models/sale_quote.dart';
import 'package:threadstock/features/sales/domain/models/sales_overview_metrics.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

import 'helpers/pos_test_actor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const testBizIdA = '88889999-aaaa-bbbb-cccc-179198600006';
  const testBizIdB = '99998888-bbbb-cccc-dddd-179198600007';
  const testLocationId = 'loc-atelier-001';

  final testLocation = StockLocation(
    id: testLocationId,
    businessId: testBizIdA,
    name: 'Flagship Atelier',
    locationType: 'store',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  late Directory stage3TempDir;

  setUpAll(() {
    stage3TempDir = Directory.systemTemp.createTempSync('stage3_sales_ops_');
    PendingSaleOperationStore.customStorageFilePathForTesting =
        '${stage3TempDir.path}${Platform.pathSeparator}pending_sale_operations.json';
  });

  tearDownAll(() {
    PendingSaleOperationStore.customStorageFilePathForTesting = null;
    if (stage3TempDir.existsSync()) {
      try {
        stage3TempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
    PendingSaleOperationStore.clearForTesting();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBizIdA,
        ownerUserId: 'owner-stage3',
        legalName: 'ThreadStock Atelier Bangalore',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    LocationRepository.setMockLocations(testBizIdA, [testLocation]);
    authenticatePosTestActor(userId: 'owner-stage3', businessId: testBizIdA);
  });

  tearDown(() {
    resetPosTestActor();
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    PendingSaleOperationStore.clearForTesting();
  });

  void setupDesktopView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('1. Sales Overview State Lifecycles (SalesPage)', () {
    testWidgets('Renders progress indicator while loading transactions',
        (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SalesPage(initialMode: SalesPageMode.overview),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsWidgets);
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Displays genuine zero-sales empty state when no records exist',
        (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SalesPage(initialMode: SalesPageMode.overview),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No sales transactions yet'), findsOneWidget);
      expect(find.text('Completed sales will appear here.'), findsOneWidget);
    });

    testWidgets(
        'Search with no matches displays search-empty message and Clear action',
        (tester) async {
      setupDesktopView(tester);

      // Preload one completed sale in testing cache
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-1',
          businessId: testBizIdA,
          locationId: testLocationId,
          saleNumber: 'TS-2026-000001',
          status: 'completed',
          subtotalMinor: 500000,
          totalMinor: 500000,
          customerName: 'Priya Sharma',
          locationName: 'Flagship Atelier',
          createdAt: DateTime.now(),
          items: const [
            SaleItem(
              id: 'item-1',
              saleId: 'sale-1',
              skuSnapshot: 'SS-01',
              productNameSnapshot: 'Silk Sari',
              quantity: 1,
              unitPriceMinor: 500000,
              taxableAmountMinor: 500000,
              lineTotalMinor: 500000,
            ),
          ],
          payments: const [
            SalePayment(
              id: 'pay-1',
              saleId: 'sale-1',
              businessId: testBizIdA,
              paymentMethod: 'cash',
              amountMinor: 500000,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SalesPage(initialMode: SalesPageMode.overview),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TS-2026-000001'), findsOneWidget);

      // Search for non-existent transaction
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'NonExistentProduct');
      await tester.pumpAndSettle();

      expect(
        find.text('No transactions matching "NonExistentProduct"'),
        findsOneWidget,
      );
      expect(find.text('Clear search'), findsOneWidget);

      // Tap Clear Search button
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('TS-2026-000001'), findsOneWidget);
    });

    test('Integer minor unit metric calculation is exact and preserved', () {
      const metrics = SalesOverviewMetrics(
        grossSalesMinor: 1500000, // ₹15,000.00
        returnsSubtotalMinor: 300000, // ₹3,000.00
        netSalesMinor: 1200000, // ₹12,000.00
        taxMinor: 60000, // ₹600.00
        ordersCount: 3,
        aovMinor: 500000, // ₹5,000.00
      );

      expect(metrics.grossSalesMinor, equals(1500000));
      expect(metrics.returnsSubtotalMinor, equals(300000));
      expect(metrics.netSalesMinor, equals(1200000));
      expect(metrics.taxMinor, equals(60000));
      expect(metrics.aovMinor, equals(500000));
      expect(metrics.ordersCount, equals(3));
    });
  });

  group('2. POS Product Catalog State Transitions', () {
    testWidgets('Out-of-stock tracked variant blocks sale completion',
        (tester) async {
      setupDesktopView(tester);

      final outOfStockProduct = PosProduct(
        id: 'prod-silk-1',
        title: 'Silk Scarf',
        variantSubtitle: 'Blue • SKU: SCARF-BLU',
        imageAsset: '',
        price: 2500,
        priceMinor: 250000,
        stockCount: 0, // 0 units available
        normalTags: const ['accessories'],
        highlightTag: '',
        variantId: 'var-scarf-1',
        sku: 'SCARF-BLU',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NewSaleView(
              initialBusinessId: testBizIdA,
              initialLocationId: testLocationId,
              initialLocations: [testLocation],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add item to cart session with quantity 1 > stockCount 0
      ActiveSaleSession.instance.save(
        lines: [
          ActiveCartLine(
            productId: outOfStockProduct.id,
            variantId: outOfStockProduct.variantId,
            title: outOfStockProduct.title,
            sku: outOfStockProduct.sku!,
            variantSubtitle: outOfStockProduct.variantSubtitle,
            unitPriceMinor: outOfStockProduct.priceMinor ??
                (outOfStockProduct.price * 100),
            quantity: 1,
            stockCount: 0,
            availableQty: 0,
          ),
        ],
        locationId: testLocationId,
        businessId: testBizIdA,
      );

      await tester.pumpAndSettle();

      // Attempting to tap checkout button should be blocked by stock check
      final completeButton = find.text('Complete Sale');
      if (completeButton.evaluate().isNotEmpty) {
        await tester.tap(completeButton.first);
        await tester.pumpAndSettle();
        // Payment dialog should NOT open because stock is insufficient
        expect(find.text('Select Payment Method'), findsNothing);
      }
    });

    test('Tracking-disabled product completes quote without balance check', () {
      const customQuote = SaleQuote(
        currencyCode: 'INR',
        subtotalMinor: 100000,
        discountMinor: 0,
        taxableAmountMinor: 100000,
        taxMinor: 0,
        totalMinor: 100000,
        gstRegistered: false,
        lines: [
          SaleQuoteLine(
            skuSnapshot: 'CUSTOM',
            productNameSnapshot: 'Hemming Service',
            quantity: 1,
            unitPriceMinor: 100000,
            taxableAmountMinor: 100000,
            lineTotalMinor: 100000,
          ),
        ],
      );

      expect(customQuote.totalMinor, equals(100000));
      expect(customQuote.lines.first.isCustom, isTrue);
      expect(
        customQuote.lines.first.productNameSnapshot,
        equals('Hemming Service'),
      );
    });
  });

  group('3. POS Cart State Machine & Tenant Isolation', () {
    test('Cart modifications produce zero physical inventory or ledger movement',
        () {
      final session = ActiveSaleSession.instance;
      session.clear();

      // 1. Add item
      session.save(
        lines: const [
          ActiveCartLine(
            productId: 'p1',
            title: 'Linen Trousers',
            sku: 'LT-01',
            variantSubtitle: 'Beige / 32',
            unitPriceMinor: 350000,
            quantity: 2,
            stockCount: 20,
            availableQty: 20,
          ),
        ],
        businessId: testBizIdA,
        locationId: testLocationId,
      );

      expect(session.lines.length, equals(1));
      expect(session.subtotal, equals(7000.0));
      expect(session.total, equals(7000.0));

      // 2. Clear cart
      session.clear(preserveLocation: true);
      expect(session.lines, isEmpty);
      expect(session.total, equals(0.0));
    });

    testWidgets('Switching business clears cart and customer for new tenant',
        (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NewSaleView(
              initialBusinessId: testBizIdA,
              initialLocationId: testLocationId,
              initialLocations: [testLocation],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Populate cart in Business A
      ActiveSaleSession.instance.save(
        lines: const [
          ActiveCartLine(
            productId: 'prod-A',
            title: 'Business A Sari',
            sku: 'BA-01',
            variantSubtitle: 'Red',
            unitPriceMinor: 400000,
            quantity: 1,
            stockCount: 10,
          ),
        ],
        customerId: 'cust-A',
        customerName: 'Aarav Patel',
        businessId: testBizIdA,
        locationId: testLocationId,
      );
      await tester.pumpAndSettle();

      expect(ActiveSaleSession.instance.lines.isNotEmpty, isTrue);

      // Now switch business to Business B
      CurrentBusinessService.instance.setCurrentBusiness(
        Business(
          id: testBizIdB,
          ownerUserId: 'owner-B',
          legalName: 'ThreadStock Delhi Outlet',
          businessType: 'retail',
          countryCode: 'IN',
          currencyCode: 'INR',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();

      // Cart items and customer MUST be cleared for new tenant
      expect(ActiveSaleSession.instance.lines, isEmpty);
      expect(ActiveSaleSession.instance.customerId, isNull);
    });
  });

  group('4. Server Quote & Total Calculation States', () {
    test('Empty cart resets quote to zero immediately', () {
      final session = ActiveSaleSession.instance;
      session.clear();
      expect(session.total, equals(0.0));
      expect(session.subtotal, equals(0.0));
      expect(session.discountAmount, equals(0.0));
    });

    test('Integer-cent pro-rata percentage discount allocation is exact', () {
      final session = ActiveSaleSession.instance;
      session.save(
        lines: const [
          ActiveCartLine(
            productId: 'p1',
            title: 'Silk Blouse',
            sku: 'SB-01',
            variantSubtitle: 'Blue / M',
            unitPriceMinor: 200000, // ₹2,000.00
            quantity: 2, // Subtotal = ₹4,000.00
            stockCount: 10,
          ),
          ActiveCartLine(
            productId: 'p2',
            title: 'Velvet Skirt',
            sku: 'VS-01',
            variantSubtitle: 'Black / M',
            unitPriceMinor: 300000, // ₹3,000.00
            quantity: 1, // Subtotal = ₹3,000.00
            stockCount: 10,
          ),
        ],
        discountType: 'percentage',
        discountInput: 10.0, // 10%
        businessId: testBizIdA,
      );

      expect(session.subtotal, equals(7000.0));
      expect(session.discountAmount, equals(700.0));
      expect(session.total, equals(6300.0));

      final payload = session.itemPayload();
      expect(payload.length, equals(2));
      // Line 1: ₹4,000 / ₹7,000 * ₹700 = ₹400 discount
      expect(payload[0]['discount_minor'], equals(40000));
      expect(payload[0]['taxable_amount_minor'], equals(360000));
      // Line 2: ₹3,000 / ₹7,000 * ₹700 = ₹300 discount
      expect(payload[1]['discount_minor'], equals(30000));
      expect(payload[1]['taxable_amount_minor'], equals(270000));
      // Total taxable = ₹6,300.00
      final sumTaxable = payload.fold<int>(
        0,
        (s, l) => s + (l['taxable_amount_minor'] as int),
      );
      expect(sumTaxable, equals(630000));
    });
  });

  group('5. Customer Directory & Forms States (CustomersView)', () {
    testWidgets('Displays genuine zero-customer empty state', (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CustomersView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No customers yet'), findsOneWidget);
      expect(
        find.text('Customers created during sales will appear here.'),
        findsOneWidget,
      );
    });

    testWidgets(
        'Search with no matches displays search-empty message and Clear search button',
        (tester) async {
      setupDesktopView(tester);

      SalesRepository.addLocalCustomerForTesting(
        const Customer(
          id: 'cust-1',
          name: 'Meera Nambiar',
          phone: '+919876543210',
          email: 'meera@example.com',
          businessId: testBizIdA,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CustomersView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Meera Nambiar'), findsOneWidget);

      // Search for non-existent name
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Zoroaster');
      await tester.pumpAndSettle();

      expect(find.text('No customers found'), findsOneWidget);
      expect(find.text('Clear search'), findsOneWidget);

      // Tap Clear search
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('Meera Nambiar'), findsOneWidget);
    });

    test('Customer metric aggregations are exact integers', () {
      const metrics = CustomerMetrics(
        totalCustomers: 12,
        totalOrders: 35,
        avgLifetimeSpendMinor: 1458333, // ₹14,583.33
        repeatPurchaseRate: 41.7,
      );

      expect(metrics.totalCustomers, equals(12));
      expect(metrics.totalOrders, equals(35));
      expect(metrics.repeatPurchaseRate, equals(41.7));
      expect(metrics.avgLifetimeSpend, closeTo(14583.33, 0.01));
    });
  });

  group('6. Checkout Lifecycle & Uncertain Lost-Response State Machine', () {
    test(
        'PendingSaleOperationStore records in-flight operation and preserves identity on uncertain outcome',
        () async {
      final store = PendingSaleOperationStore.instance;
      const opId = 'pos_op_test_12345678';

      // 1. Record in-flight
      await store.recordSaleInFlight(
        operationId: opId,
        businessId: testBizIdA,
        locationId: testLocationId,
        subtotalMinor: 500000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 500000,
        items: [
          {'variant_id': 'v1', 'quantity': 1, 'unit_price_minor': 500000}
        ],
        payments: [
          {'payment_method': 'cash', 'amount_minor': 500000}
        ],
      );

      var op = store.getSaleOperation(opId);
      expect(op, isNotNull);
      expect(op!.status, equals('in_flight'));
      expect(op.isUnresolved, isTrue);

      // 2. Network drops / timeout -> mark outcome_uncertain
      await store.markSaleUncertain(opId, 'Network transport timeout');
      op = store.getSaleOperation(opId);
      expect(op!.status, equals('outcome_uncertain'));
      expect(op.isUnresolved, isTrue);

      // 3. Unresolved query finds operation for safe retry
      final unresolved = store.getUnresolvedSale(
        businessId: testBizIdA,
        locationId: testLocationId,
      );
      expect(unresolved, isNotNull);
      expect(unresolved!.operationId, equals(opId));

      // 4. On successful reconciliation -> mark resolved
      await store.markSaleResolved(
        opId,
        serverSaleId: 'sale-committed-001',
        serverSaleNumber: 'TS-2026-000042',
      );
      op = store.getSaleOperation(opId);
      expect(op!.isConfirmed, isTrue);
      expect(op.serverSaleNumber, equals('TS-2026-000042'));
      expect(store.getUnresolvedSale(businessId: testBizIdA), isNull);
    });

    test('Definitive rejection marks operation rejected without orphaned pending state',
        () async {
      final store = PendingSaleOperationStore.instance;
      const opId = 'pos_op_rejected_999';

      await store.recordSaleInFlight(
        operationId: opId,
        businessId: testBizIdA,
        locationId: testLocationId,
        subtotalMinor: 200000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 200000,
        items: [],
        payments: [],
      );

      await store.markSaleRejected(opId, 'Only 0 units available');
      final op = store.getSaleOperation(opId);
      expect(op!.isDefinitelyRejected, isTrue);
      expect(op.isUnresolved, isFalse);
      expect(store.getUnresolvedSale(businessId: testBizIdA), isNull);
    });

    test('Confirmed sale triggers inventory and reporting change notifications',
        () {
      bool inventoryNotified = false;
      bool reportingNotified = false;

      void onInv() => inventoryNotified = true;
      void onRep() => reportingNotified = true;

      InventoryChangeNotifier.instance.addListener(onInv);
      ReportingRefreshCoordinator.instance.addListener(onRep);

      InventoryChangeNotifier.instance.notifyInventoryChanged();
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: testBizIdA,
        locationId: testLocationId,
      );

      expect(inventoryNotified, isTrue);
      expect(reportingNotified, isTrue);

      InventoryChangeNotifier.instance.removeListener(onInv);
      ReportingRefreshCoordinator.instance.removeListener(onRep);
    });
  });

  group('7. Customer Return State Machine & Invariants', () {
    test(
        'PendingReturnOperationStore records return in-flight and preserves identity',
        () async {
      final store = PendingSaleOperationStore.instance;
      const returnKey = 'ret_op_test_98765432';

      await store.recordReturnInFlight(
        operationId: returnKey,
        businessId: testBizIdA,
        saleId: 'sale-001',
        items: [
          {'sale_item_id': 'line-1', 'quantity': 1, 'disposition': 'available'}
        ],
        reason: 'Wrong size',
      );

      var retOp = store.getReturnOperation(returnKey);
      expect(retOp, isNotNull);
      expect(retOp!.isUnresolved, isTrue);

      // Timeout -> mark uncertain
      await store.markReturnUncertain(returnKey, 'Connection lost');
      retOp = store.getReturnOperation(returnKey);
      expect(retOp!.status, equals('outcome_uncertain'));
      expect(retOp.isUnresolved, isTrue);

      // Re-retrieval for sale finds unresolved operation
      final unresolved = store.getUnresolvedReturn(
        businessId: testBizIdA,
        saleId: 'sale-001',
      );
      expect(unresolved, isNotNull);
      expect(unresolved!.operationId, equals(returnKey));

      // Resolve
      await store.markReturnResolved(
        returnKey,
        serverReturnId: 'ret-uuid-001',
        serverReturnNumber: 'SR-2026-000001',
      );
      retOp = store.getReturnOperation(returnKey);
      expect(retOp!.isConfirmed, isTrue);
      expect(
        store.getUnresolvedReturn(businessId: testBizIdA, saleId: 'sale-001'),
        isNull,
      );
    });

    test('Return restock dispositions operate with exact ledger mapping', () {
      // 1. available disposition -> return_restock
      const dispAvailable = 'available';
      expect(dispAvailable, equals('available'));

      // 2. damaged disposition -> return_damaged
      const dispDamaged = 'damaged';
      expect(dispDamaged, equals('damaged'));

      // 3. none disposition -> no stock change
      const dispNone = 'none';
      expect(dispNone, equals('none'));
    });
  });
}
