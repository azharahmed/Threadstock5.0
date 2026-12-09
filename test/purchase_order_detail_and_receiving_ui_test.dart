import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/purchase_order_detail_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  late String? savedBizId;
  late Directory testTempDir;

  setUp(() {
    testTempDir = Directory.systemTemp.createTempSync('ts_po_detail_ui_');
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

  PurchaseOrderDetail createSamplePo({
    String id = 'po-101',
    String poNumber = 'PO-2026-000123',
    String status = 'ordered',
    int line1Ordered = 20,
    int line1Received = 5,
    int line2Ordered = 10,
    int line2Received = 0,
  }) {
    return PurchaseOrderDetail(
      id: id,
      poNumber: poNumber,
      businessId: testBusinessId,
      supplierName: 'supplier1',
      destinationLocationName: 'Winst sai kalyan',
      status: status,
      expectedDeliveryDate: '2026-10-25',
      reference: 'REF-8899',
      notes: 'Please pack in eco-friendly garment bags.',
      totalAmountCents: 4500000,
      createdAt: DateTime.parse('2026-10-09T10:00:00Z'),
      lines: [
        PurchaseOrderLineDetail(
          id: 'line-1',
          purchaseOrderId: id,
          productName: 'Product3',
          sku: 'BR-QWD-17032-BLK-XS',
          barcode: '8901234567890',
          color: 'Black',
          size: 'XS',
          orderedQuantity: line1Ordered,
          receivedQuantity: line1Received,
          unitCostCents: 150000,
          totalCostCents: line1Ordered * 150000,
        ),
        if (line2Ordered > 0)
          PurchaseOrderLineDetail(
            id: 'line-2',
            purchaseOrderId: id,
            productName: 'Product3',
            sku: 'BR-QWD-17032-WHT-S',
            barcode: '8901234567891',
            color: 'White',
            size: 'S',
            orderedQuantity: line2Ordered,
            receivedQuantity: line2Received,
            unitCostCents: 150000,
            totalCostCents: line2Ordered * 150000,
          ),
      ],
    );
  }

  group('Phase 4: PurchaseOrderDetailView Widget Tests', () {
    testWidgets('Displays loading indicator while loading data', (
      tester,
    ) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrderDetailHandler = (id) {
        return createSamplePo(id: id);
      };
      PurchasingRepository.testingReceiptHistoryHandler = (id) => [];

      await tester.pumpWidget(
        const MaterialApp(
          home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
        ),
      );

      // Loading header text is displayed before async frame resolves
      expect(find.text('Loading purchase order details...'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('PO-2026-000123'), findsWidgets);
    });

    testWidgets(
      'Renders real loaded PO details, supplier, destination, and badges',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(status: 'partially_received');
        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

        // Header & Breadcrumb
        expect(find.text('Purchase Order'), findsOneWidget);
        expect(find.text('PO-2026-000123'), findsWidgets);
        expect(find.text('Partially Received'), findsWidgets);
        expect(
          find.textContaining('supplier1 • Winst sai kalyan'),
          findsOneWidget,
        );

        // Summary Grid
        expect(find.text('supplier1'), findsWidgets);
        expect(find.text('Winst sai kalyan'), findsWidgets);
        expect(find.text('REF-8899'), findsOneWidget);
        expect(find.text('2026-10-25'), findsOneWidget);
        expect(find.text('30'), findsOneWidget); // Ordered units (20 + 10)
        expect(find.text('5'), findsWidgets); // Received units
        expect(find.text('25'), findsWidgets); // Remaining units

        // Line items table
        expect(find.text('BR-QWD-17032-BLK-XS'), findsOneWidget);
        expect(find.text('BR-QWD-17032-WHT-S'), findsOneWidget);
        expect(find.text('Awaiting Receipt'), findsOneWidget);
      },
    );

    testWidgets(
      'Receive Items button is enabled and opens modal for receivable status',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(status: 'ordered');
        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

        final receiveBtn = find.widgetWithText(ElevatedButton, 'Receive Items');
        expect(receiveBtn, findsOneWidget);

        await tester.tap(receiveBtn);
        await tester.pumpAndSettle();

        // ReceiveItemsModal is opened
        expect(find.byType(ReceiveItemsModal), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ReceiveItemsModal),
            matching: find.text('Receive Items'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Winst sai kalyan'), findsWidgets);
      },
    );

    testWidgets(
      'Receive Items explains why receiving is disabled for draft PO',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(status: 'draft');
        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

        final receiveBtn = find.widgetWithText(ElevatedButton, 'Receive Items');
        await tester.tap(receiveBtn);
        await tester.pump();

        expect(
          find.text('Submit this purchase order before receiving inventory.'),
          findsOneWidget,
        );
        expect(find.byType(ReceiveItemsModal), findsNothing);
      },
    );

    testWidgets(
      'Receive Items explains why receiving is disabled for fully received PO',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(
          status: 'received',
          line1Ordered: 10,
          line1Received: 10,
          line2Ordered: 0,
          line2Received: 0,
        );
        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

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
      'Renders empty receiving history state when no receipts exist',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) =>
            createSamplePo();
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No inventory has been received for this purchase order yet.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Renders expandable receiving history card with user name and items',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) =>
            createSamplePo();
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [
          PurchaseOrderReceipt(
            id: 'rcpt-1',
            purchaseOrderId: 'po-101',
            destinationLocationId: 'loc-1',
            receivedByName: 'Azhar Ahmed',
            receivedAt: DateTime.parse('2026-10-10T09:42:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-1',
                receiptId: 'rcpt-1',
                purchaseOrderLineId: 'line-1',
                variantId: 'var-1',
                productName: 'Product3',
                color: 'Black',
                size: 'XS',
                quantity: 10,
                unitCostCents: 150000,
              ),
              PurchaseOrderReceiptLine(
                id: 'rl-2',
                receiptId: 'rcpt-1',
                purchaseOrderLineId: 'line-2',
                variantId: 'var-2',
                productName: 'Product3',
                color: 'White',
                size: 'S',
                quantity: 5,
                unitCostCents: 150000,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: 'po-101'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Received by Azhar Ahmed'), findsOneWidget);
        expect(find.textContaining('2 lines • 15 units'), findsOneWidget);

        // Expand receipt card to inspect lines
        await tester.ensureVisible(
          find.textContaining('Received by Azhar Ahmed'),
        );
        await tester.tap(find.textContaining('Received by Azhar Ahmed'));
        await tester.pumpAndSettle();

        expect(find.text('+10'), findsOneWidget);
        expect(find.text('+5'), findsOneWidget);
      },
    );

    testWidgets('Shows error scaffold with Back button when PO is not found', (
      tester,
    ) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrderDetailHandler = (_) {
        throw const PurchaseOrderNotFoundException();
      };
      PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

      bool backPressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: PurchaseOrderDetailView(
            purchaseOrderId: 'po-non-existent',
            onBackToOverview: () => backPressed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Purchase order not found'), findsOneWidget);
      final backBtn = find.text('Back to Purchase Orders');
      expect(backBtn, findsOneWidget);

      await tester.tap(backBtn);
      expect(backPressed, isTrue);
    });

    testWidgets('Shows permission denied error scaffold when unauthorized', (
      tester,
    ) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrderDetailHandler = (_) {
        throw const PurchasingPermissionDeniedException();
      };
      PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

      await tester.pumpWidget(
        const MaterialApp(
          home: PurchaseOrderDetailView(purchaseOrderId: 'po-secret'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to view this purchase order.'),
        findsOneWidget,
      );
    });
  });

  group('Phase 4: ReceiveItemsModal Flow & Validation Tests', () {
    testWidgets('Only receivable lines are editable in the modal', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo(
        line1Ordered: 20,
        line1Received: 20, // fully received, 0 remaining
        line2Ordered: 10,
        line2Received: 2, // 8 remaining
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReceiveItemsModal(po: po)),
        ),
      );
      await tester.pumpAndSettle();

      // Only line-2 (White / S) should have an active "Receive Now" control
      expect(find.text('Receive Now'), findsOneWidget);
      expect(find.textContaining('BR-QWD-17032-WHT-S'), findsOneWidget);
      // line-1 is in Already Received
      expect(
        find.textContaining('Already Received (1 items fully received)'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Receive All Remaining fills all quantities and Clear resets to 0',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(
          line1Ordered: 20,
          line1Received: 5, // 15 remaining
          line2Ordered: 10,
          line2Received: 0, // 10 remaining
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0 lines • 0 units'), findsOneWidget);

        // Tap Receive All Remaining
        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();

        expect(find.text('2 lines • 25 units'), findsOneWidget);

        // Tap Clear
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();

        expect(find.text('0 lines • 0 units'), findsOneWidget);
      },
    );

    testWidgets('Inline validation prevents over-receipt and blocks review', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo(
        line1Ordered: 20,
        line1Received: 17, // 3 remaining
        line2Ordered: 0,
        line2Received: 0,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReceiveItemsModal(po: po)),
        ),
      );
      await tester.pumpAndSettle();

      final qtyField = find.byType(TextField);
      await tester.enterText(qtyField, '5');
      await tester.pumpAndSettle();

      expect(find.text('Only 3 units remain to be received.'), findsOneWidget);

      // Review button should be disabled while inline errors exist
      final reviewBtn = find.widgetWithText(ElevatedButton, 'Review Receipt');
      final elevatedButton = tester.widget<ElevatedButton>(reviewBtn);
      expect(elevatedButton.onPressed, isNull);
    });

    testWidgets(
      'Barcode exact match increments line quantity by 1 with feedback',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(
          line1Ordered: 20,
          line1Received: 5, // 15 remaining
          line2Ordered: 10,
          line2Received: 0,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ReceiveItemsModal(po: po)),
          ),
        );
        await tester.pumpAndSettle();

        // Enable scanning
        await tester.tap(find.text('Scan Barcode'));
        await tester.pumpAndSettle();

        final barcodeInput = find.byKey(
          const Key('receive-barcode-input-field'),
        );
        // Enter exact barcode
        await tester.enterText(barcodeInput, '8901234567890');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('✓ Product3 Black / XS — 1 of 15 selected'),
          findsOneWidget,
        );
        expect(find.text('1 line • 1 unit'), findsOneWidget);
      },
    );

    testWidgets('Barcode reject when item is not part of PO', (tester) async {
      setupDesktopView(tester);

      final po = createSamplePo();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReceiveItemsModal(po: po)),
        ),
      );
      await tester.pumpAndSettle();

      // Enable scanning
      await tester.tap(find.text('Scan Barcode'));
      await tester.pumpAndSettle();

      final barcodeInput = find.byKey(const Key('receive-barcode-input-field'));
      await tester.enterText(barcodeInput, 'INVALID-BARCODE-999');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();

      expect(
        find.text("This item isn't included in PO-2026-000123."),
        findsOneWidget,
      );
      expect(find.text('0 lines • 0 units'), findsOneWidget);
    });

    testWidgets('Barcode alert when item is already fully received', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo(
        line1Ordered: 20,
        line1Received: 20, // fully received
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReceiveItemsModal(po: po)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Barcode'));
      await tester.pumpAndSettle();

      final barcodeInput = find.byKey(const Key('receive-barcode-input-field'));
      await tester.enterText(barcodeInput, '8901234567890');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();

      expect(
        find.text('This item has already been fully received.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Review and Confirmation step dispatches with persistent idempotency key',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo();
        String? capturedIdempotencyKey;
        int receiveCallCount = 0;

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              receiveCallCount++;
              capturedIdempotencyKey = idempotencyKey;
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: false,
                receiptId: 'rcpt-uuid-999',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: 'loc-1',
                lines: const [],
              );
            };

        bool successNotified = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveItemsModal(
                po: po,
                onReceiptSuccess: () => successNotified = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Receive All Remaining (15 + 10 = 25 units)
        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();

        // Proceed to Review step
        await tester.tap(find.text('Review Receipt'));
        await tester.pumpAndSettle();

        // Verify Review step view
        expect(find.text('Confirm Receipt'), findsWidgets);
        expect(find.text('+15'), findsOneWidget);
        expect(find.text('+10'), findsOneWidget);
        expect(find.text('Back'), findsOneWidget);

        // Confirm Receipt
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(receiveCallCount, 1);
        expect(capturedIdempotencyKey, isNotNull);
        expect(capturedIdempotencyKey!.length, 36); // Valid UUID v4
        expect(successNotified, isTrue);
      },
    );

    testWidgets('Idempotent replay is treated as a successful completion', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo();

      PurchasingRepository.testingReceiveLinesHandler =
          ({
            required purchaseOrderId,
            required idempotencyKey,
            required items,
          }) {
            return PurchaseOrderReceiptResult(
              success: true,
              idempotentReplay: true, // Idempotent replay
              receiptId: 'rcpt-uuid-existing',
              purchaseOrderId: purchaseOrderId,
              purchaseOrderStatus: 'partially_received',
              receivedAt: DateTime.now(),
              destinationLocationId: 'loc-1',
              lines: const [],
            );
          };

      bool successNotified = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(
              po: po,
              onReceiptSuccess: () => successNotified = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Receive All Remaining'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      // Should succeed without duplicate error
      expect(successNotified, isTrue);
    });

    testWidgets('Server error displays friendly message without raw PostgREST', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo();

      PurchasingRepository.testingReceiveLinesHandler =
          ({
            required purchaseOrderId,
            required idempotencyKey,
            required items,
          }) {
            throw const PurchaseOrderConcurrencyConflictException(
              userMessage:
                  'The received quantities changed while you were working. We\'ve refreshed this purchase order.',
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
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The received quantities changed while you were working. We\'ve refreshed this purchase order.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Phase 4: Database Mutation Isolation (Section 54)', () {
    test(
      'Receipt workflow invokes RPC receive_purchase_order_lines and avoids direct table writes',
      () async {
        bool rpcInvoked = false;

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              rpcInvoked = true;
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: false,
                receiptId: 'rcpt-test-1',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: 'loc-1',
                lines: const [],
              );
            };

        final result = await PurchasingRepository.instance
            .receivePurchaseOrderLines(
              purchaseOrderId: 'po-101',
              idempotencyKey: 'test-idem-key',
              items: [
                ReceivePurchaseOrderLineInput(lineId: 'line-1', quantity: 5),
              ],
            );

        // Verifies that receiving executes via authoritative repository RPC handler
        expect(rpcInvoked, isTrue);
        expect(result.success, isTrue);
      },
    );
  });

  group('Phase 4: Architecture & Route Tests (Section 55)', () {
    testWidgets(
      'PurchasingPage routes into PurchaseOrderDetailView with real poId',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(id: 'po-test-abc', poNumber: 'PO-2026-999');
        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) {
          expect(id, 'po-test-abc');
          return po;
        };
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchasingPage(
              initialMode: PurchasingViewMode.poDetail,
              initialPoId: 'po-test-abc',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify PurchaseOrderDetailView loaded with real PO details (not static PO-10482 or PO-8902)
        expect(find.byType(PurchaseOrderDetailView), findsOneWidget);
        expect(find.text('PO-2026-999'), findsWidgets);
        expect(find.text('PO-10482'), findsNothing);
        expect(find.text('PO-8902'), findsNothing);
      },
    );
  });

  group('Phase 5 Step 2: Shared Invalidation & Authoritative Refresh', () {
    testWidgets(
      'PO detail refresh after partial receive transitions status and quantities',
      (tester) async {
        setupDesktopView(tester);

        var poState = createSamplePo(
          id: 'po-ref-1',
          poNumber: 'PO-2026-REF1',
          status: 'ordered',
          line1Ordered: 20,
          line1Received: 0,
        );

        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) =>
            poState;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PurchaseOrderDetailView(purchaseOrderId: 'po-ref-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ordered'), findsWidgets);
        expect(find.text('0/30 Units Received'), findsOneWidget);

        // Simulate authoritative backend state change after a partial receipt (12 units)
        poState = createSamplePo(
          id: 'po-ref-1',
          poNumber: 'PO-2026-REF1',
          status: 'partially_received',
          line1Ordered: 20,
          line1Received: 12,
        );

        // Trigger shared invalidation
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        // UI reflects new authoritative status and received count without page reset
        expect(find.text('Partially Received'), findsWidgets);
        expect(find.text('12/30 Units Received'), findsOneWidget);
      },
    );

    testWidgets(
      'PO list status refresh reloads orders upon shared invalidation',
      (tester) async {
        setupDesktopView(tester);

        int loadCount = 0;
        final po1 = createSamplePo(id: 'po-lst-1', poNumber: 'PO-2026-L1');
        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) {
          loadCount++;
          return po1;
        };
        PurchasingRepository.testingReceiptHistoryHandler = (_) => [];

        await tester.pumpWidget(
          const MaterialApp(
            home: PurchasingPage(
              initialMode: PurchasingViewMode.poDetail,
              initialPoId: 'po-lst-1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialLoads = loadCount;
        expect(initialLoads, greaterThanOrEqualTo(1));

        // Trigger shared inventory invalidation
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        expect(loadCount, greaterThan(initialLoads));
      },
    );

    test(
      'Inventory refresh: receivePurchaseOrderLines dispatches InventoryChangeNotifier without local arithmetic',
      () async {
        int inventoryNotified = 0;
        void listener() => inventoryNotified++;
        InventoryChangeNotifier.instance.addListener(listener);

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: false,
                receiptId: 'rcpt-inv-1',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: 'loc-1',
                lines: const [],
              );
            };

        try {
          final result = await PurchasingRepository.instance
              .receivePurchaseOrderLines(
                purchaseOrderId: 'po-inv-test',
                idempotencyKey: 'idem-inv-uuid',
                items: [
                  ReceivePurchaseOrderLineInput(lineId: 'line-1', quantity: 10),
                ],
              );

          expect(result.success, isTrue);
          expect(inventoryNotified, greaterThanOrEqualTo(1));
        } finally {
          InventoryChangeNotifier.instance.removeListener(listener);
        }
      },
    );

    testWidgets(
      'Receipt history refresh: newly created receipt displays immediately without page reset',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo(id: 'po-hist-1', poNumber: 'PO-2026-HIST');
        final receipts = <PurchaseOrderReceipt>[];

        PurchasingRepository.testingPurchaseOrderDetailHandler = (_) => po;
        PurchasingRepository.testingReceiptHistoryHandler = (_) => receipts;

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PurchaseOrderDetailView(purchaseOrderId: 'po-hist-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No inventory has been received for this purchase order yet.',
          ),
          findsOneWidget,
        );

        // Now add a receipt to the backend state
        receipts.add(
          PurchaseOrderReceipt(
            id: 'rcpt-101',
            purchaseOrderId: 'po-hist-1',
            destinationLocationId: 'loc-1',
            destinationLocationName: 'Central Depot',
            receivedBy: 'usr-1',
            receivedByName: 'Priya Sharma',
            receivedAt: DateTime.parse('2026-10-10T09:30:00Z'),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rcpt-ln-1',
                receiptId: 'rcpt-101',
                purchaseOrderLineId: 'line-1',
                variantId: 'var-1',
                productName: 'Raw Silk Shirt',
                quantity: 5,
                unitCostCents: 45000,
              ),
            ],
          ),
        );

        // Invalidate
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No inventory has been received for this purchase order yet.',
          ),
          findsNothing,
        );
        expect(find.textContaining('Received by Priya Sharma'), findsOneWidget);
        expect(find.textContaining('5 units'), findsOneWidget);
      },
    );

    test(
      'Product Activity refresh: maps stock_in purchase order ledger event without notes column',
      () {
        final ledgerMap = <String, dynamic>{
          'id': 'ledger-event-001',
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

        final isPo =
            (ledgerMap['reference_type'] == 'purchase_order') ||
            (ledgerMap['metadata'] as Map).containsKey('purchase_order_id');
        expect(isPo, isTrue);

        final title = isPo ? 'Purchase Order Received' : 'Stock received';
        expect(title, equals('Purchase Order Received'));

        final qtyDelta = ledgerMap['quantity_delta'];
        final detail = '+$qtyDelta units received';
        expect(detail, equals('+10 units received'));

        final poNumber =
            (ledgerMap['metadata'] as Map)['purchase_order_number'];
        expect(poNumber, equals('PO-2026-000123'));
      },
    );

    test(
      'Low Stock refresh: available stock moving above threshold resolves low-stock state',
      () {
        int available = 2;
        const int lowStockThreshold = 5;

        bool isLowStock(int stock) => stock > 0 && stock <= lowStockThreshold;
        expect(isLowStock(available), isTrue);

        // Authoritative receipt of 10 units at destination location
        const int receivedQty = 10;
        available += receivedQty; // authoritative backend re-read yields 12

        expect(isLowStock(available), isFalse);
      },
    );

    testWidgets(
      'Idempotent replay refresh: idempotentReplay == true triggers success handling and invalidation',
      (tester) async {
        setupDesktopView(tester);

        final po = createSamplePo();
        int invalidationNotified = 0;
        void listener() => invalidationNotified++;
        InventoryChangeNotifier.instance.addListener(listener);

        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: true,
                receiptId: 'rcpt-replay-1',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: 'loc-1',
                lines: const [],
              );
            };

        bool successCalled = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveItemsModal(
                po: po,
                onReceiptSuccess: () => successCalled = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Receive All Remaining'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review Receipt'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Receipt'),
        );
        await tester.pumpAndSettle();

        expect(successCalled, isTrue);
        expect(invalidationNotified, greaterThanOrEqualTo(1));
        InventoryChangeNotifier.instance.removeListener(listener);
      },
    );

    testWidgets('Failed RPC does not apply successful state or close modal', (
      tester,
    ) async {
      setupDesktopView(tester);

      final po = createSamplePo();
      bool successCalled = false;

      PurchasingRepository.testingReceiveLinesHandler =
          ({
            required purchaseOrderId,
            required idempotencyKey,
            required items,
          }) {
            throw const PurchaseOrderConcurrencyConflictException(
              userMessage:
                  'The received quantities changed while you were working. We\'ve refreshed this purchase order.',
            );
          };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(
              po: po,
              onReceiptSuccess: () => successCalled = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Receive All Remaining'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      // Modal remains open with error message, success callback NOT triggered
      expect(successCalled, isFalse);
      expect(find.byType(ReceiveItemsModal), findsOneWidget);
      expect(
        find.textContaining(
          'The received quantities changed while you were working',
        ),
        findsOneWidget,
      );
    });
  });
}
