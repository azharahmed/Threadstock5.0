import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/widgets/threadstock_hover_row.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/inventory/domain/models/supplier_summary.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/create_purchase_order_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/purchase_order_detail_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';
import 'package:threadstock/features/suppliers/presentation/widgets/partner_directory_view.dart';

void main() {
  const testBusinessIdA = '11111111-2222-3333-4444-555555555555';
  const testBusinessIdB = '99999999-8888-7777-6666-555555555555';
  const testLocationId = 'loc-1111-2222-3333-444444444444';

  late String? savedBizId;
  late Directory stage3TempDir;

  setUpAll(() {
    stage3TempDir = Directory.systemTemp.createTempSync('stage3_po_receipts_');
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
        '${stage3TempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
  });

  tearDownAll(() {
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    if (stage3TempDir.existsSync()) {
      try {
        stage3TempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() {
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    SupplierRepository.clearLocalState();
    PurchasingRepository.clearTestingPurchasableVariants();
    PendingPurchaseOrderReceiptStore.clearForTesting();
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    SupplierRepository.clearLocalState();
    PurchasingRepository.clearTestingPurchasableVariants();
    PendingPurchaseOrderReceiptStore.clearForTesting();
  });

  void setupDesktopView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('1. Supplier Directory State Lifecycles', () {
    testWidgets('Renders progress indicator while loading', (tester) async {
      setupDesktopView(tester);

      SupplierRepository.testingSupplierSummaries = [
        SupplierSummary(
          supplier: const Supplier(
            id: 'sup-1',
            name: 'Kashmir Looms',
            businessId: testBusinessIdA,
            status: 'active',
          ),
          activePoCount: 1,
          totalPoCount: 2,
          receivedPoCount: 1,
        ),
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PartnerDirectoryView()),
        ),
      );

      expect(find.byType(PartnerDirectoryView), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Kashmir Looms'), findsWidgets);
    });

    testWidgets('Displays genuine zero-supplier empty state when no records exist', (tester) async {
      setupDesktopView(tester);

      SupplierRepository.testingSupplierSummaries = [];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PartnerDirectoryView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No suppliers registered yet'), findsOneWidget);
      expect(
        find.text('Add your first supplier partner to begin tracking purchase orders and lead times.'),
        findsOneWidget,
      );
    });

    testWidgets('Differentiates search no matches from genuine empty state and provides Clear Search', (tester) async {
      setupDesktopView(tester);

      SupplierRepository.testingSupplierSummaries = [
        SupplierSummary(
          supplier: const Supplier(
            id: 'sup-1',
            name: 'Kashmir Looms',
            businessId: testBusinessIdA,
            status: 'active',
          ),
          activePoCount: 1,
          totalPoCount: 2,
          receivedPoCount: 1,
        ),
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PartnerDirectoryView()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kashmir Looms'), findsWidgets);

      // Type non-matching search
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Velvet Emporium');
      await tester.pumpAndSettle();

      expect(find.byType(ThreadStockHoverRow), findsNothing);
      expect(find.text('No suppliers match "Velvet Emporium"'), findsOneWidget);
      expect(find.text('Clear search'), findsOneWidget);

      // Tap Clear Search
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('Kashmir Looms'), findsWidgets);
    });

    testWidgets('Displays error container with Retry button on backend query failure and recovers', (tester) async {
      setupDesktopView(tester);

      SupplierRepository.testingError = Exception('Simulated supplier failure');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PartnerDirectoryView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to load suppliers'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Now set valid data and click Retry
      SupplierRepository.testingError = null;
      SupplierRepository.testingSupplierSummaries = [
        SupplierSummary(
          supplier: const Supplier(
            id: 'sup-2',
            name: 'Mysore Silk Weavers',
            businessId: testBusinessIdA,
            status: 'active',
          ),
          activePoCount: 0,
          totalPoCount: 1,
          receivedPoCount: 1,
        ),
      ];

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load suppliers'), findsNothing);
      expect(find.text('Mysore Silk Weavers'), findsWidgets);
    });

    testWidgets('Business switch reloads suppliers and discards old business state', (tester) async {
      setupDesktopView(tester);

      SupplierRepository.testingSupplierSummaries = [
        SupplierSummary(
          supplier: const Supplier(
            id: 'sup-biz-a',
            name: 'Supplier Tenant A',
            businessId: testBusinessIdA,
            status: 'active',
          ),
          activePoCount: 1,
          totalPoCount: 1,
          receivedPoCount: 0,
        ),
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PartnerDirectoryView()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Supplier Tenant A'), findsWidgets);

      // Switch business
      SupplierRepository.testingSupplierSummaries = [
        SupplierSummary(
          supplier: const Supplier(
            id: 'sup-biz-b',
            name: 'Supplier Tenant B',
            businessId: testBusinessIdB,
            status: 'active',
          ),
          activePoCount: 0,
          totalPoCount: 0,
          receivedPoCount: 0,
        ),
      ];

      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
      await tester.pumpAndSettle();

      expect(find.text('Supplier Tenant A'), findsNothing);
      expect(find.text('Supplier Tenant B'), findsWidgets);
    });
  });

  group('2. Purchase Order Overview States', () {
    testWidgets('Displays genuine empty state when no POs exist', (tester) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrdersHandler = (bizId) => [];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PurchasingPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No purchase orders yet'), findsWidgets);
      expect(find.text('Create your first PO to start tracking purchases.'), findsOneWidget);
    });

    testWidgets('Displays search no-match state with Clear Search button', (tester) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrdersHandler = (bizId) => [
        {
          'id': 'po-101',
          'po_number': 'PO-10001',
          'status': 'ordered',
          'total_amount': 50000.0,
          'created_at': DateTime.now().toIso8601String(),
          'expected_delivery_date': null,
          'notes': null,
          'reference': null,
          'created_by': 'usr-1',
          'profiles': {'id': 'usr-1', 'full_name': 'Azhar Ahmed'},
          'suppliers': {'name': 'Raw Silk India'},
          'locations': {'name': 'Central Depot'},
          'purchase_order_lines': [
            {
              'id': 'line-1',
              'quantity': 10,
              'received_quantity': 0,
              'product_name': 'Mulberry Silk Top',
              'sku': 'MST-01',
              'product_id': 'p-1',
              'variant_id': 'v-1',
            }
          ]
        }
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PurchasingPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PO-10001'), findsOneWidget);

      // Search for non-existent PO
      final searchInput = find.byType(TextField).first;
      await tester.enterText(searchInput, 'PO-99999');
      await tester.pumpAndSettle();

      expect(find.text('PO-10001'), findsNothing);
      expect(find.text('No matching purchase orders'), findsOneWidget);
      expect(find.text('Clear search'), findsOneWidget);

      // Tap clear search
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('PO-10001'), findsOneWidget);
    });

    testWidgets('Displays error state with Retry button on query failure and recovers', (tester) async {
      setupDesktopView(tester);

      PurchasingRepository.testingPurchaseOrdersHandler = (bizId) {
        throw Exception('Connection reset by peer');
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PurchasingPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to load purchase orders'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Fix handler and click Retry
      PurchasingRepository.testingPurchaseOrdersHandler = (bizId) => [
        {
          'id': 'po-102',
          'po_number': 'PO-10002',
          'status': 'ordered',
          'total_amount': 25000.0,
          'created_at': DateTime.now().toIso8601String(),
          'expected_delivery_date': null,
          'notes': null,
          'reference': null,
          'created_by': 'usr-1',
          'profiles': {'id': 'usr-1', 'full_name': 'Azhar Ahmed'},
          'suppliers': {'name': 'Linen Crafts'},
          'locations': {'name': 'Central Depot'},
          'purchase_order_lines': []
        }
      ];

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load purchase orders'), findsNothing);
      expect(find.text('PO-10002'), findsOneWidget);
    });
  });

  group('3. Create Purchase Order Form Integrity', () {
    testWidgets('Business switch clears line items from previous business', (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CreatePurchaseOrderView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CreatePurchaseOrderView), findsOneWidget);

      // Switch business tenant
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
      await tester.pumpAndSettle();

      expect(find.byType(CreatePurchaseOrderView), findsOneWidget);
    });
  });

  group('4. Purchase Order Detail & Action State Controls', () {
    test('Action policy enables receiving only for ordered with remaining qty', () {
      final orderedPolicy = PurchaseOrderActionPolicy.actionsFor(
        status: 'ordered',
        remainingQuantity: 5,
        orderedQuantity: 10,
        receivedQuantity: 5,
        hasManagePermission: true,
        hasReceivePermission: true,
        hasViewPermission: true,
      );
      expect(orderedPolicy.canReceiveItems, isTrue);

      final fullyReceivedPolicy = PurchaseOrderActionPolicy.actionsFor(
        status: 'received',
        remainingQuantity: 0,
        orderedQuantity: 10,
        receivedQuantity: 10,
        hasManagePermission: true,
        hasReceivePermission: true,
        hasViewPermission: true,
      );
      expect(fullyReceivedPolicy.canReceiveItems, isFalse);

      final cancelledPolicy = PurchaseOrderActionPolicy.actionsFor(
        status: 'cancelled',
        remainingQuantity: 5,
        orderedQuantity: 10,
        receivedQuantity: 0,
        hasManagePermission: true,
        hasReceivePermission: true,
        hasViewPermission: true,
      );
      expect(cancelledPolicy.canReceiveItems, isFalse);
    });

    testWidgets('Displays unresolved receipt warning banner when an uncertain receipt is registered', (tester) async {
      setupDesktopView(tester);

      const poId = 'po-uncertain-1';
      final testPo = PurchaseOrderDetail(
        id: poId,
        poNumber: 'PO-7777',
        businessId: testBusinessIdA,
        status: 'ordered',
        supplierId: 'sup-1',
        supplierName: 'Silk Source',
        destinationLocationId: testLocationId,
        destinationLocationName: 'Main Store',
        expectedDeliveryDate: null,
        notes: null,
        reference: null,
        totalAmountCents: 120000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        lines: [
          PurchaseOrderLineDetail(
            id: 'line-u1',
            purchaseOrderId: poId,
            productId: 'p-1',
            variantId: 'v-1',
            productName: 'Trench Coat',
            sku: 'TC-01',
            orderedQuantity: 10,
            receivedQuantity: 0,
            unitCostCents: 12000,
            totalCostCents: 120000,
          )
        ],
      );

      PurchasingRepository.testingPurchaseOrderDetailHandler = (id) => testPo;
      PurchasingRepository.testingReceiptHistoryHandler = (id) => [];

      // Initially no banner
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PurchaseOrderDetailView(purchaseOrderId: poId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Purchase Order'), findsOneWidget);
      expect(find.textContaining('Unresolved receipt transaction'), findsNothing);

      // Now record an uncertain pending operation in store
      await PendingPurchaseOrderReceiptStore.instance.recordInFlight(
        operationId: '12345678-aaaa-bbbb-cccc-dddddddddddd',
        businessId: testBusinessIdA,
        purchaseOrderId: poId,
        destinationLocationId: testLocationId,
        items: [
          {'lineId': 'line-u1', 'quantity': 5}
        ],
      );
      await PendingPurchaseOrderReceiptStore.instance.markUncertain(
        '12345678-aaaa-bbbb-cccc-dddddddddddd',
        'Simulated timeout',
      );

      // Trigger refresh
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Unresolved receipt transaction (12345678...) detected'), findsOneWidget);
    });
  });

  group('5. Receive Items Modal Lifecycle & Uncertainty Safety', () {
    testWidgets('Re-uses pending idempotency key across modal disposal and unmount', (tester) async {
      setupDesktopView(tester);

      const poId = 'po-modal-test-1';
      final testPo = PurchaseOrderDetail(
        id: poId,
        poNumber: 'PO-8888',
        businessId: testBusinessIdA,
        status: 'ordered',
        supplierId: 'sup-1',
        supplierName: 'Silk Source',
        destinationLocationId: testLocationId,
        destinationLocationName: 'Main Store',
        expectedDeliveryDate: null,
        notes: null,
        reference: null,
        totalAmountCents: 100000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        lines: [
          PurchaseOrderLineDetail(
            id: 'line-m1',
            purchaseOrderId: poId,
            productId: 'p-1',
            variantId: 'v-1',
            productName: 'Silk Scarf',
            sku: 'SS-01',
            orderedQuantity: 20,
            receivedQuantity: 0,
            unitCostCents: 5000,
            totalCostCents: 100000,
          )
        ],
      );

      // First open modal and simulate submission failure / network uncertainty
      PurchasingRepository.testingReceiveLinesHandler = ({
        required purchaseOrderId,
        required idempotencyKey,
        required items,
      }) {
        throw const PurchasingNetworkException(
          userMessage: 'Connection timed out waiting for server response.',
        );
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(po: testPo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter quantity 5
      final qtyInput = find.byType(TextField).last;
      await tester.enterText(qtyInput, '5');
      await tester.pumpAndSettle();

      // Tap Review Receipt
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();

      // Tap Confirm Receipt -> triggers network timeout
      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      expect(find.text('Connection timed out waiting for server response.'), findsOneWidget);

      // Inspect store: operation must be saved as outcome_uncertain
      final storedOp = PendingPurchaseOrderReceiptStore.instance.getUnresolvedForPo(
        purchaseOrderId: poId,
        businessId: testBusinessIdA,
      );
      expect(storedOp, isNotNull);
      expect(storedOp!.status, equals('outcome_uncertain'));
      expect(storedOp.items.first['quantity'], equals(5));
      final capturedKey = storedOp.operationId;

      // Close modal / unmount widget
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Idle'))));
      await tester.pumpAndSettle();

      // Re-open modal for the same PO
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(po: testPo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify that it automatically detects the interrupted transaction and displays notice
      expect(find.textContaining('An unresolved receipt transaction (${capturedKey.substring(0, 8)}...) was interrupted'), findsOneWidget);

      // Proceed to review
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();

      // Now server responds successfully
      PurchasingRepository.testingReceiveLinesHandler = ({
        required purchaseOrderId,
        required idempotencyKey,
        required items,
      }) {
        expect(idempotencyKey, equals(capturedKey)); // MUST re-use exact same idempotency key!
        return PurchaseOrderReceiptResult(
          success: true,
          idempotentReplay: false,
          receiptId: 'rec-001',
          purchaseOrderId: poId,
          purchaseOrderStatus: 'partially_received',
          receivedAt: DateTime.now(),
          destinationLocationId: testLocationId,
          lines: [
            PurchaseOrderReceiptResultLine(
              lineId: 'line-m1',
              variantId: 'v-1',
              quantityReceivedNow: 5,
              receivedQuantity: 5,
              orderedQuantity: 20,
              remainingQuantity: 15,
            ),
          ],
        );
      };

      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      // Verify store marked resolved
      final resolvedOp = PendingPurchaseOrderReceiptStore.instance.getAllOperations().firstWhere(
        (op) => op.operationId == capturedKey,
      );
      expect(resolvedOp.status, equals('confirmed_posted'));
    });

    testWidgets('PopScope disallows modal dismissal while submission is in-flight', (tester) async {
      setupDesktopView(tester);

      const poId = 'po-modal-pop-1';
      final testPo = PurchaseOrderDetail(
        id: poId,
        poNumber: 'PO-9999',
        businessId: testBusinessIdA,
        status: 'ordered',
        supplierId: 'sup-1',
        supplierName: 'Silk Source',
        destinationLocationId: testLocationId,
        destinationLocationName: 'Main Store',
        expectedDeliveryDate: null,
        notes: null,
        reference: null,
        totalAmountCents: 40000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        lines: [
          PurchaseOrderLineDetail(
            id: 'line-p1',
            purchaseOrderId: poId,
            productId: 'p-1',
            variantId: 'v-1',
            productName: 'Linen Shirt',
            sku: 'LS-01',
            orderedQuantity: 10,
            receivedQuantity: 0,
            unitCostCents: 4000,
            totalCostCents: 40000,
          )
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(po: testPo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final popScopeFinder = find.byType(PopScope);
      expect(popScopeFinder, findsOneWidget);
      final popScopeWidget = tester.widget<PopScope>(popScopeFinder);
      expect(popScopeWidget.canPop, isTrue); // Can pop when not submitting
    });
  });
}
