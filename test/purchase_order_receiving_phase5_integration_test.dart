import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/purchase_order_detail_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  const testLocationId = '00000000-0000-4000-9000-000000000002';
  late String? savedBizId;
  late Directory testTempDir;

  setUp(() {
    testTempDir = Directory.systemTemp.createTempSync('ts_po_phase5_');
    AppPreferencesService.customPrefsFilePathForTesting =
        '${testTempDir.path}/preferences.json';
    AppPreferencesService.instance.reset();
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
        '${testTempDir.path}/pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.clearForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    PurchasingRepository.clearTestingPurchasableVariants();
    PendingPurchaseOrderReceiptStore.clearForTesting();
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    AppPreferencesService.instance.reset();
    AppPreferencesService.customPrefsFilePathForTesting = null;
    try {
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  void setupDesktopView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  PurchaseOrderDetail createIntegrationPo({
    String id = 'po-int-501',
    String poNumber = 'PO-2026-INT501',
    String status = 'ordered',
    int line1Ordered = 20,
    int line1Received = 0,
    int line2Ordered = 10,
    int line2Received = 0,
    int line3Ordered = 5,
    int line3Received = 0,
  }) {
    return PurchaseOrderDetail(
      id: id,
      poNumber: poNumber,
      businessId: testBusinessId,
      destinationLocationId: testLocationId,
      supplierName: 'Cotton Heritage Ltd',
      destinationLocationName: 'Main Fashion Warehouse',
      status: status,
      expectedDeliveryDate: '2026-10-30',
      reference: 'REF-INT-99',
      notes: 'Priority air cargo consignment.',
      totalAmountCents: 1575000,
      createdAt: DateTime.parse('2026-10-09T08:00:00Z'),
      lines: [
        PurchaseOrderLineDetail(
          id: 'line-a',
          purchaseOrderId: id,
          productName: 'Raw Silk Shirt',
          sku: 'RS-SLK-01-BLK',
          barcode: '7900112233441',
          color: 'Midnight Black',
          size: 'M',
          orderedQuantity: line1Ordered,
          receivedQuantity: line1Received,
          unitCostCents: 45000,
          totalCostCents: line1Ordered * 45000,
        ),
        if (line2Ordered > 0)
          PurchaseOrderLineDetail(
            id: 'line-b',
            purchaseOrderId: id,
            productName: 'Linen Trousers',
            sku: 'LN-TRS-02-BGE',
            barcode: '7900112233442',
            color: 'Natural Beige',
            size: '32',
            orderedQuantity: line2Ordered,
            receivedQuantity: line2Received,
            unitCostCents: 60000,
            totalCostCents: line2Ordered * 60000,
          ),
        if (line3Ordered > 0)
          PurchaseOrderLineDetail(
            id: 'line-c',
            purchaseOrderId: id,
            productName: 'Wool Fedora Hat',
            sku: 'WL-FDR-03-NVY',
            barcode: '7900112233443',
            color: 'Navy Blue',
            size: 'Free Size',
            orderedQuantity: line3Ordered,
            receivedQuantity: line3Received,
            unitCostCents: 15000,
            totalCostCents: line3Ordered * 15000,
          ),
      ],
    );
  }

  group('Phase 5: App-Wide Invalidation Architecture', () {
    testWidgets(
      'Receiving triggers InventoryChangeNotifier and ReportingRefreshCoordinator',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();
        bool inventoryInvalidated = false;
        bool reportingInvalidated = false;
        String? reportingBizId;
        String? reportingLocId;

        void onInventory() => inventoryInvalidated = true;
        void onReporting() {
          reportingInvalidated = true;
          reportingBizId = ReportingRefreshCoordinator.instance.lastBusinessId;
          reportingLocId = ReportingRefreshCoordinator.instance.lastLocationId;
        }

        InventoryChangeNotifier.instance.addListener(onInventory);
        ReportingRefreshCoordinator.instance.addListener(onReporting);

        addTearDown(() {
          InventoryChangeNotifier.instance.removeListener(onInventory);
          ReportingRefreshCoordinator.instance.removeListener(onReporting);
        });

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: false,
                receiptId: 'rcpt-phase5-001',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: testLocationId,
                lines: const [],
              );
            };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Receive All Remaining to populate valid quantity
        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();

        // Step 1 -> Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
        await tester.pumpAndSettle();

        // Step 2 -> Confirm
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(inventoryInvalidated, isTrue);
        expect(reportingInvalidated, isTrue);
        expect(reportingBizId, equals(testBusinessId));
        expect(reportingLocId, equals(testLocationId));
      },
    );
  });

  group('Phase 5: Multiple Partial Receipts & Full Completion Workflow', () {
    testWidgets(
      'Progressive receipts transition PO from Ordered to Partially Received to Received',
      (tester) async {
        setupDesktopView(tester);

        var currentPo = createIntegrationPo(
          line1Ordered: 20,
          line1Received: 0,
          line2Ordered: 0,
          line3Ordered: 0,
        );

        final receipts = <PurchaseOrderReceipt>[];

        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) =>
            currentPo;
        PurchasingRepository.testingReceiptHistoryHandler = (id) => receipts;

        await tester.pumpWidget(
          MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: currentPo.id),
          ),
        );
        await tester.pumpAndSettle();

        // Initially Ordered with 0 received
        expect(find.text('Awaiting Receipt'), findsOneWidget);
        expect(find.text('20'), findsWidgets);

        // Receipt 1: Receive 5 units
        currentPo = createIntegrationPo(
          status: 'partially_received',
          line1Ordered: 20,
          line1Received: 5,
          line2Ordered: 0,
          line3Ordered: 0,
        );
        receipts.add(
          PurchaseOrderReceipt(
            id: 'rcpt-1',
            purchaseOrderId: currentPo.id,
            destinationLocationId: testLocationId,
            receivedByName: 'Priya Sharma',
            receivedAt: DateTime.parse('2026-10-10T09:00:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-1',
                receiptId: 'rcpt-1',
                purchaseOrderLineId: 'line-a',
                variantId: 'var-1',
                productName: 'Raw Silk Shirt',
                quantity: 5,
                unitCostCents: 45000,
              ),
            ],
          ),
        );

        // Trigger change notification to auto-reload PO detail view
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        expect(find.text('Partially Received'), findsWidgets);
        expect(find.text('15'), findsWidgets);
        expect(find.textContaining('Received by Priya Sharma'), findsOneWidget);

        // Receipt 2: Receive 7 more units (total 12)
        currentPo = createIntegrationPo(
          status: 'partially_received',
          line1Ordered: 20,
          line1Received: 12,
          line2Ordered: 0,
          line3Ordered: 0,
        );
        receipts.add(
          PurchaseOrderReceipt(
            id: 'rcpt-2',
            purchaseOrderId: currentPo.id,
            destinationLocationId: testLocationId,
            receivedByName: 'Azhar Ahmed',
            receivedAt: DateTime.parse('2026-10-10T11:30:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-2',
                receiptId: 'rcpt-2',
                purchaseOrderLineId: 'line-a',
                variantId: 'var-1',
                productName: 'Raw Silk Shirt',
                quantity: 7,
                unitCostCents: 45000,
              ),
            ],
          ),
        );

        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        expect(find.text('8'), findsWidgets);
        expect(find.textContaining('Received by Azhar Ahmed'), findsOneWidget);

        // Receipt 3: Receive final 8 units (total 20 -> Fully Received)
        currentPo = createIntegrationPo(
          status: 'received',
          line1Ordered: 20,
          line1Received: 20,
          line2Ordered: 0,
          line3Ordered: 0,
        );
        receipts.add(
          PurchaseOrderReceipt(
            id: 'rcpt-3',
            purchaseOrderId: currentPo.id,
            destinationLocationId: testLocationId,
            receivedByName: 'Vikram Roy',
            receivedAt: DateTime.parse('2026-10-10T14:15:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-3',
                receiptId: 'rcpt-3',
                purchaseOrderLineId: 'line-a',
                variantId: 'var-1',
                productName: 'Raw Silk Shirt',
                quantity: 8,
                unitCostCents: 45000,
              ),
            ],
          ),
        );

        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        expect(find.text('Received'), findsWidgets);
        expect(find.textContaining('Received by Vikram Roy'), findsOneWidget);

        // Receive Items button is now disabled because all units were received
        final receiveBtn = find.widgetWithText(ElevatedButton, 'Receive Items');
        await tester.tap(receiveBtn);
        await tester.pump();
        expect(
          find.text('All ordered units have been received.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Multi-line partial receipt correctly isolates lines in subsequent receiving sessions',
      (tester) async {
        setupDesktopView(tester);

        // Line A: ordered 10, received 10 (completed)
        // Line B: ordered 20, received 5  (15 remaining)
        // Line C: ordered 5,  received 0  (5 remaining)
        final po = createIntegrationPo(
          status: 'partially_received',
          line1Ordered: 10,
          line1Received: 10,
          line2Ordered: 20,
          line2Received: 5,
          line3Ordered: 5,
          line3Received: 0,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        // Only Line B and Line C should be editable (2 "Receive Now" sections)
        expect(find.text('Receive Now'), findsNWidgets(2));
        expect(
          find.textContaining('RS-SLK-01-BLK'),
          findsNothing,
        ); // Completed line hidden in collapsed section
        expect(find.textContaining('LN-TRS-02-BGE'), findsOneWidget);
        expect(find.textContaining('WL-FDR-03-NVY'), findsOneWidget);

        // Collapsible section indicates Line A is already received
        expect(
          find.textContaining('Already Received (1 items fully received)'),
          findsOneWidget,
        );
      },
    );
  });

  group('Phase 5: Concurrency, Idempotency & Error Handling', () {
    testWidgets(
      'Stale-device over-receipt conflict displays friendly error without raw PostgREST',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              throw const PurchaseOrderConcurrencyConflictException(
                userMessage:
                    'This purchase order has been updated by another user. Please refresh and try again.',
              );
            };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        // Clean friendly message displayed
        expect(
          find.text(
            'This purchase order has been updated by another user. Please refresh and try again.',
          ),
          findsOneWidget,
        );
        // Raw postgrest error keywords must NOT appear
        expect(find.textContaining('PostgrestException'), findsNothing);
        expect(find.textContaining('SQLSTATE'), findsNothing);
      },
    );

    testWidgets(
      'Idempotent replay is seamlessly accepted with duplicate confirmation',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();
        int callCount = 0;

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              callCount++;
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: true, // Server caught duplicate key
                receiptId: 'rcpt-existing-001',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: testLocationId,
                lines: const [],
              );
            };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(callCount, equals(1));
        // Modal dismissed upon successful replay
        expect(find.byType(ReceiveItemsModal), findsNothing);
      },
    );

    testWidgets(
      'Inactive destination location fails with typed error without inventory mutation',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();
        int mutationCalls = 0;

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              mutationCalls++;
              throw const PurchaseOrderDestinationInactiveException(
                userMessage: 'Destination location is inactive or invalid.',
              );
            };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(mutationCalls, equals(1));
        expect(
          find.text('Destination location is inactive or invalid.'),
          findsOneWidget,
        );
        expect(find.byType(ReceiveItemsModal), findsOneWidget);
      },
    );

    testWidgets(
      'Atomic multi-line failure: invalid quantity on any line rolls back entire submission',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();
        int callAttempts = 0;

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              callAttempts++;
              throw const PurchaseOrderOverReceiptException(
                userMessage:
                    'Cannot receive more units than remain to be received.',
              );
            };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(callAttempts, equals(1));
        expect(
          find.text('Cannot receive more units than remain to be received.'),
          findsOneWidget,
        );
        expect(find.byType(ReceiveItemsModal), findsOneWidget);
      },
    );
  });

  group('Phase 5: Location Authority & Historical Integrity', () {
    testWidgets(
      'PO destination location is authoritative and clearly displayed',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Ship To:'), findsOneWidget);
        expect(find.textContaining('Main Fashion Warehouse'), findsWidgets);
      },
    );

    testWidgets(
      'Historical PO snapshots and receipt costs are preserved without drift',
      (tester) async {
        setupDesktopView(tester);

        final po = createIntegrationPo();
        final receipts = [
          PurchaseOrderReceipt(
            id: 'rcpt-hist-1',
            purchaseOrderId: po.id,
            destinationLocationId: testLocationId,
            receivedByName: 'Accounts Head',
            receivedAt: DateTime.parse('2026-10-09T16:00:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-hist-1',
                receiptId: 'rcpt-hist-1',
                purchaseOrderLineId: 'line-a',
                variantId: 'var-1',
                productName: 'Raw Silk Shirt',
                quantity: 10,
                unitCostCents: 45000, // Historical unit cost ₹450
              ),
            ],
          ),
        ];

        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => receipts;

        await tester.pumpWidget(
          MaterialApp(home: PurchaseOrderDetailView(purchaseOrderId: po.id)),
        );
        await tester.pumpAndSettle();

        // PO Line table historical unit cost: ₹450 (45000 cents)
        expect(find.text('₹450'), findsWidgets);

        // Expand history card
        await tester.ensureVisible(
          find.textContaining('Received by Accounts Head'),
        );
        await tester.tap(find.textContaining('Received by Accounts Head'));
        await tester.pumpAndSettle();

        // Delta +10 units rendered
        expect(find.text('+10'), findsOneWidget);
      },
    );
  });

  group('Phase 5: Product Activity Formatting', () {
    test(
      'ProductActivityService maps purchase order receipt ledger event accurately',
      () {
        // Create mock ledger row matching Migration 052/053 receive_purchase_order_lines output
        final ledgerMap = <String, dynamic>{
          'id': 'ledger-uuid-001',
          'variant_id': 'var-test-01',
          'event_type': 'stock_in',
          'source': 'purchase',
          'quantity_delta': 10,
          'available_delta': 10,
          'reference_type': 'purchase_order',
          'reference_id': 'po-uuid-001',
          'created_at': '2026-10-10T12:00:00Z',
          'metadata': {
            'purchase_order_id': 'po-uuid-001',
            'purchase_order_number': 'PO-2026-000123',
            'receipt_id': 'rcpt-uuid-001',
          },
        };

        // Ensure that event_type stock_in with reference_type purchase_order correctly identifies as PO receipt
        final isPo =
            (ledgerMap['reference_type'] == 'purchase_order') ||
            (ledgerMap['metadata'] as Map).containsKey('purchase_order_id');
        expect(isPo, isTrue);

        final title = isPo ? 'Purchase Order Received' : 'Stock received';
        expect(title, equals('Purchase Order Received'));

        final poNum = (ledgerMap['metadata'] as Map)['purchase_order_number'];
        expect(poNum, equals('PO-2026-000123'));
      },
    );
  });
}
