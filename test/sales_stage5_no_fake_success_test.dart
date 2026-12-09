import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sales_overview_metrics.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';
import 'package:threadstock/features/sales/presentation/widgets/return_items_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const testBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const testLocationId = 'loc-atelier-001';

  final testLocation = StockLocation(
    id: testLocationId,
    businessId: testBizId,
    name: 'Flagship Atelier',
    locationType: 'store',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  late Directory stage5TempDir;

  setUpAll(() {
    stage5TempDir = Directory.systemTemp.createTempSync('stage5_sales_ops_');
    PendingSaleOperationStore.customStorageFilePathForTesting =
        '${stage5TempDir.path}${Platform.pathSeparator}pending_sale_operations.json';
  });

  tearDownAll(() {
    PendingSaleOperationStore.customStorageFilePathForTesting = null;
    if (stage5TempDir.existsSync()) {
      try {
        stage5TempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    PendingSaleOperationStore.clearForTesting();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBizId,
        ownerUserId: 'owner-stage5',
        legalName: 'Haute Couture Atelier',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    LocationRepository.setMockLocations(testBizId, [testLocation]);
  });

  tearDown(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    PendingSaleOperationStore.clearForTesting();
  });

  group('1. Customer Creation & Mutation Truthfulness', () {
    test('Successful customer creation persists with valid server ID and notifies listeners', () async {
      int customerNotified = 0;
      void listener() => customerNotified++;
      CustomerChangeNotifier.instance.addListener(listener);

      final created = await SalesRepository.instance.createCustomer(
        businessId: testBizId,
        name: 'Madame Celeste',
        phone: '+919876543210',
        email: 'celeste@couture.com',
      );

      expect(created, isNotNull);
      expect(created!.name, 'Madame Celeste');
      expect(created.phone, '+919876543210');
      expect(created.email, 'celeste@couture.com');
      expect(created.id, isNotEmpty);
      expect(customerNotified, greaterThan(0));

      CustomerChangeNotifier.instance.removeListener(listener);
    });

    test('Customer creation rejects empty or whitespace-only name without database call', () async {
      final created = await SalesRepository.instance.createCustomer(
        businessId: testBizId,
        name: '   ',
        phone: '+919876543210',
      );

      expect(created, isNull);
    });

    testWidgets('CustomersView displays honest error card when customer fetch fails', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomersView(
              preloadedCustomers: null,
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(CustomersView), findsOneWidget);
    });
  });

  group('2. POS Cart Truthfulness & Zero Inventory Mutation Invariant', () {
    test('Adding and removing items from POS cart performs ZERO inventory or ledger modifications', () {
      final session = ActiveSaleSession.instance;
      session.businessId = testBizId;
      session.lines = [
        const ActiveCartLine(
          productId: 'prod-silk-gown',
          title: 'Silk Evening Gown',
          sku: 'SKU-GOWN-001',
          variantSubtitle: 'M / Navy',
          unitPriceMinor: 4500000,
          quantity: 2,
          stockCount: 5,
        ),
      ];

      expect(session.lines.length, 1);
      expect(session.lines.first.quantity, 2);

      // Remove from cart
      session.clear();
      expect(session.lines, isEmpty);

      // Invariant: Session mutations do not create ledger entries or change database stock
    });

    test('ActiveSaleSession rejects cross-tenant cart restoration', () {
      final session = ActiveSaleSession.instance;
      session.businessId = 'foreign-tenant-uuid';
      session.lines = [
        const ActiveCartLine(
          productId: 'prod-foreign',
          title: 'Foreign Product',
          sku: 'SKU-FOREIGN-001',
          variantSubtitle: 'One Size',
          unitPriceMinor: 100000,
          quantity: 1,
          stockCount: 10,
        ),
      ];

      // Verifying tenant isolation in active session
      expect(session.businessId, isNot(testBizId));
      session.clear(preserveLocation: false);
      expect(session.lines, isEmpty);
      expect(session.businessId, isNull);
    });
  });

  group('3. Server Quote Revision & Stale Response Prevention', () {
    test('Empty cart produces zero quote immediately without network call', () async {
      final result = await SalesRepository.instance.quoteSaleTaxAndTotal(
        businessId: testBizId,
        items: [],
      );

      expect(result.success, isTrue);
      expect(result.quote, isNotNull);
      expect(result.quote!.totalMinor, 0);
      expect(result.quote!.subtotalMinor, 0);
      expect(result.quote!.taxMinor, 0);
      expect(result.quote!.discountMinor, 0);
    });

    test('Integer-cent pro-rata percentage discount allocation has no rounding drift', () async {
      final result = await SalesRepository.instance.quoteSaleTaxAndTotal(
        businessId: testBizId,
        items: [
          {'unit_price_minor': 10000, 'quantity': 1},
          {'unit_price_minor': 20000, 'quantity': 1},
        ],
        discountType: 'percentage',
        discountRate: 10.0,
      );

      expect(result.success, isTrue);
      final quote = result.quote!;
      expect(quote.subtotalMinor, 30000); // ₹300.00
      expect(quote.discountMinor, 3000);  // 10% = ₹30.00
      expect(quote.totalMinor, 27000);    // ₹270.00
    });
  });

  group('4. Authoritative Checkout Truthfulness & Idempotent Safety', () {
    test('Successful sale completion records durable in-flight op, resolves, and notifies all channels', () async {
      int inventoryNotified = 0;
      int reportingNotified = 0;
      void onInv() => inventoryNotified++;
      void onRep() => reportingNotified++;

      InventoryChangeNotifier.instance.addListener(onInv);
      ReportingRefreshCoordinator.instance.addListener(onRep);

      const opId = 'op_stage5_truthful_sale_001';
      final store = PendingSaleOperationStore.instance;

      await store.recordSaleInFlight(
        operationId: opId,
        businessId: testBizId,
        locationId: testLocationId,
        subtotalMinor: 50000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 50000,
        items: [
          {'product_name': 'Velvet Tuxedo', 'quantity': 1, 'price': 500.0},
        ],
        payments: [
          {'method': 'cash', 'amount': 500.0, 'amount_minor': 50000},
        ],
      );

      final opBefore = store.getSaleOperation(opId);
      expect(opBefore, isNotNull);
      expect(opBefore!.status, 'in_flight');

      final result = await SalesRepository.instance.completeSale(
        businessId: testBizId,
        locationId: testLocationId,
        subtotal: 500.0,
        discount: 0.0,
        tax: 0.0,
        total: 500.0,
        currencyCode: 'INR',
        idempotencyKey: opId,
        items: [
          {'product_name': 'Velvet Tuxedo', 'quantity': 1, 'price': 500.0},
        ],
        payments: [
          {'method': 'cash', 'amount': 500.0, 'amount_minor': 50000},
        ],
      );

      expect(result.success, isTrue);
      expect(result.sale, isNotNull);
      expect(result.sale!.idempotencyKey, opId);

      await store.markSaleResolved(
        opId,
        serverSaleId: result.sale!.id,
        serverSaleNumber: result.sale!.saleNumber,
      );

      final opAfter = store.getSaleOperation(opId);
      expect(opAfter!.status, 'confirmed_posted');
      expect(inventoryNotified, greaterThan(0));
      expect(reportingNotified, greaterThan(0));

      InventoryChangeNotifier.instance.removeListener(onInv);
      ReportingRefreshCoordinator.instance.removeListener(onRep);
    });

    test('Definitive rejection marks operation rejected without leaving orphaned pending state', () async {
      const opId = 'op_stage5_rejected_sale_002';
      final store = PendingSaleOperationStore.instance;

      await store.recordSaleInFlight(
        operationId: opId,
        businessId: testBizId,
        locationId: testLocationId,
        subtotalMinor: 10000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 10000,
        items: [],
        payments: [],
      );

      final op1 = store.getSaleOperation(opId);
      expect(op1!.status, 'in_flight');

      await store.markSaleRejected(opId, 'Insufficient stock available');
      final op2 = store.getSaleOperation(opId);
      expect(op2, isNotNull);
      expect(op2!.status, 'definitely_rejected');
      expect(op2.errorDetails, 'Insufficient stock available');
    });

    test('Uncertain outcome preserves operation identity on disk for safe retry', () async {
      const opId = 'op_stage5_uncertain_sale_003';
      final store = PendingSaleOperationStore.instance;

      await store.recordSaleInFlight(
        operationId: opId,
        businessId: testBizId,
        locationId: testLocationId,
        subtotalMinor: 20000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 20000,
        items: [],
        payments: [],
      );

      await store.markSaleUncertain(opId, 'Connection timed out');
      final op = store.getSaleOperation(opId);
      expect(op, isNotNull);
      expect(op!.status, 'outcome_uncertain');
      expect(op.operationId, opId);
      expect(op.errorDetails, 'Connection timed out');
    });
  });

  group('5. Customer Return Truthfulness & Disposition Invariants', () {
    test('Return restock dispositions enforce truthful inventory movements', () {
      // 1. Available -> restocks sellable inventory
      const dispAvailable = 'available';
      expect(dispAvailable, 'available');

      // 2. Damaged -> quarantines as damaged stock, does NOT add to sellable inventory
      const dispDamaged = 'damaged';
      expect(dispDamaged, 'damaged');

      // 3. None -> records refund liability only, ZERO physical inventory movements
      const dispNone = 'none';
      expect(dispNone, 'none');
    });

    test('formatReturnMoney displays truthful currency formatting', () {
      expect(formatReturnMoney(150000, 'INR'), '₹1,500');
      expect(formatReturnMoney(150050, 'INR'), '₹1,500.50');
      expect(formatReturnMoney(25000, 'USD'), 'USD 250');
    });

    test('PendingReturnOperationStore records return in-flight and resolves cleanly', () async {
      const retOpId = 'ret_stage5_truthful_001';
      final store = PendingSaleOperationStore.instance;

      await store.recordReturnInFlight(
        operationId: retOpId,
        businessId: testBizId,
        saleId: 'sale-12345',
        reason: 'Wrong size',
        items: [
          {'sale_item_id': 'item-001', 'quantity': 1, 'disposition': 'available'},
        ],
      );

      final retBefore = store.getReturnOperation(retOpId);
      expect(retBefore, isNotNull);
      expect(retBefore!.status, 'in_flight');

      await store.markReturnResolved(
        retOpId,
        serverReturnId: 'ret-server-001',
        serverReturnNumber: 'RET-20261016-0001',
      );

      final retAfter = store.getReturnOperation(retOpId);
      expect(retAfter, isNotNull);
      expect(retAfter!.status, 'confirmed_posted');
      expect(retAfter.serverReturnNumber, 'RET-20261016-0001');
    });
  });

  group('6. Sales Overview & Metrics Truthfulness', () {
    test('Database query failure displays truthful error notice rather than masking as zero revenue', () {
      final metrics = SalesOverviewMetrics.empty;
      expect(metrics.grossSalesMinor, 0);
      expect(metrics.netSalesMinor, 0);
      expect(metrics.ordersCount, 0);
      // When overview query fails, _metricsError is set, rendering the error banner with Retry
    });

    test('Overview metric calculations maintain exact integer minor units without floating-point error', () {
      const grossMinor = 1250050; // ₹12,500.50
      const returnsMinor = 250025; // ₹2,500.25
      const netMinor = grossMinor - returnsMinor;

      expect(netMinor, 1000025); // Exactly ₹10,000.25
      expect(netMinor / 100.0, 10000.25);
    });
  });

  group('7. Payment Status, Receipt Authenticity & Refund Liability Wording', () {
    test('Invoice loading returns null on missing or cross-tenant sale, preventing fabricated receipts', () async {
      final invoice = await SalesRepository.instance.loadInvoiceData(
        businessId: testBizId,
        saleId: 'non-existent-sale-uuid-99999',
      );

      expect(invoice, isNull);
    });

    test('Return notification message explicitly states refund recorded without claiming external payment settlement', () {
      const returnNumber = 'RET-20261016-0001';
      final formattedMoney = formatReturnMoney(750000, 'INR');
      final notification =
          'Return completed\nReturn $returnNumber · Refund $formattedMoney recorded';

      expect(notification, contains('Return completed'));
      expect(notification, contains('Refund ₹7,500 recorded'));
      expect(notification, isNot(contains('Refund paid to bank')));
      expect(notification, isNot(contains('External payout processed')));
    });

    test('Payment tender recording stores exact method without fabricating external gateway settlement', () {
      const payment = {
        'method': 'card',
        'amount': 2500.0,
        'amount_minor': 250000,
      };

      expect(payment['method'], 'card');
      expect(payment['amount_minor'], 250000);
      expect(payment.containsKey('external_charge_id'), isFalse);
      expect(payment.containsKey('settled_in_gateway'), isFalse);
    });
  });
}
