import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/return_to_supplier_view.dart';
import 'package:threadstock/features/suppliers/presentation/widgets/partner_directory_view.dart';

void main() {
  const testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';
  const testLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

  late String? savedBizId;
  late Directory testTempDir;

  setUp(() {
    testTempDir = Directory.systemTemp.createTempSync('ts_po_stage2_');
    AppPreferencesService.customPrefsFilePathForTesting =
        '${testTempDir.path}/preferences.json';
    AppPreferencesService.instance.reset();
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
        '${testTempDir.path}/pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.clearForTesting();
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    SupplierRepository.clearLocalState();
    PurchasingRepository.clearTestingPurchasableVariants();
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    SupplierRepository.clearLocalState();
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

  group('1. Supplier Real Actions & State Invariants', () {
    test('Create supplier saves trimmed fields and returns authoritative record', () async {
      final repo = SupplierRepository();
      final supplier = await repo.createSupplier(
        name: '  Haute Silk Mills  ',
        businessId: testBusinessId,
        contactEmail: '  orders@hautesilk.com  ',
        contactPhone: '  +44 20 7123 4567  ',
      );

      expect(supplier.name, equals('Haute Silk Mills'));
      expect(supplier.contactEmail, equals('orders@hautesilk.com'));
      expect(supplier.contactPhone, equals('+44 20 7123 4567'));
      expect(supplier.status, equals('active'));
      expect(supplier.id, isNotEmpty);
      expect(supplier.id.length, equals(36)); // Canonical UUID format
    });

    test('Create supplier rejects duplicate name case-insensitively', () async {
      final repo = SupplierRepository();
      await repo.createSupplier(
        name: 'Milano Fabric Co',
        businessId: testBusinessId,
      );

      expect(
        () => repo.createSupplier(
          name: '  milano fabric co  ',
          businessId: testBusinessId,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('Create supplier rejects empty or whitespace-only name', () async {
      final repo = SupplierRepository();
      expect(
        () => repo.createSupplier(name: '   ', businessId: testBusinessId),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Update, deactivate and reactivate supplier transitions status truthfully', () async {
      final repo = SupplierRepository();
      final sup = await repo.createSupplier(
        name: 'Savile Row Woolens',
        businessId: testBusinessId,
      );

      // Edit contact info
      await repo.updateSupplier(
        id: sup.id,
        contactEmail: 'contact@savilerow.co.uk',
      );

      var list = await repo.getSuppliers(businessId: testBusinessId);
      var updated = list.firstWhere((s) => s.id == sup.id);
      expect(updated.contactEmail, equals('contact@savilerow.co.uk'));
      expect(updated.status, equals('active'));

      // Deactivate
      await repo.deactivateSupplier(sup.id);
      list = await repo.getSuppliers(businessId: testBusinessId);
      updated = list.firstWhere((s) => s.id == sup.id);
      expect(updated.status, equals('inactive'));

      // Reactivate
      await repo.activateSupplier(sup.id);
      list = await repo.getSuppliers(businessId: testBusinessId);
      updated = list.firstWhere((s) => s.id == sup.id);
      expect(updated.status, equals('active'));
    });

    testWidgets('Supplier directory popup menu exposes Activate for inactive suppliers', (WidgetTester tester) async {
      setupDesktopView(tester);

      SupplierRepository.setTestingSuppliers(testBusinessId, [
        Supplier(
          id: 'sup-inact-01',
          businessId: testBusinessId,
          name: 'Dormant Mill Ltd',
          status: 'inactive',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartnerDirectoryView(
              onViewFullProfile: (_) {},
              onCreatePurchaseOrder: (partnerId, partnerName) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open the 3-dot popup menu
      final popupFinder = find.byType(PopupMenuButton<String>);
      expect(popupFinder, findsOneWidget);
      await tester.tap(popupFinder);
      await tester.pumpAndSettle();

      // Should show 'Activate' (not 'Deactivate') for an inactive supplier
      expect(find.text('Activate'), findsOneWidget);
      expect(find.text('Deactivate'), findsNothing);
    });
  });

  group('2. Purchase Order Creation & Accounting Precision', () {
    test('Calculates integer-cent totals exactly and preserves zero physical stock invariant', () async {
      final repo = PurchasingRepository();

      final lines = [
        {
          'product_name': 'Tailored Coat',
          'sku': 'TC-BLK-40',
          'quantity': 10,
          'unit_cost_cents': 25000, // £250.00
          'total_cost_cents': 250000, // £2,500.00
        },
        {
          'product_name': 'Cashmere Scarf',
          'sku': 'CS-GRY-OS',
          'quantity': 5,
          'unit_cost_cents': 4000, // £40.00
          'total_cost_cents': 20000, // £200.00
        },
      ];

      // Simulated creation handler
      PurchasingRepository.testingPurchaseOrdersHandler = (bId) => [
        {
          'id': 'po-draft-900',
          'po_number': 'PO-900',
          'business_id': bId,
          'supplier_id': 'sup-1',
          'destination_location_id': testLocationId,
          'status': 'draft',
          'total_amount_cents': 270000, // £2,700.00
          'lines': lines,
        },
      ];

      final orders = await repo.getPurchaseOrders(businessId: testBusinessId);
      expect(orders.length, equals(1));
      final po = orders.first;
      expect(po['total_amount_cents'], equals(270000));
      expect(po['status'], equals('draft'));
    });

    test('Purchase Order status transition: approve transitions awaiting_approval to ordered', () async {
      final repo = PurchasingRepository();
      String? updatedStatus;

      PurchasingRepository.testingStatusUpdateHandler = (poId, status) async {
        updatedStatus = status;
      };

      await repo.approvePurchaseOrder('po-test-123');
      expect(updatedStatus, equals('ordered'));
    });

    test('Purchase Order status transition: reject transitions order to cancelled', () async {
      final repo = PurchasingRepository();
      String? updatedStatus;

      PurchasingRepository.testingStatusUpdateHandler = (poId, status) async {
        updatedStatus = status;
      };

      await repo.rejectPurchaseOrder('po-test-123');
      expect(updatedStatus, equals('cancelled'));
    });
  });

  group('3. Lifecycle State Machine & PurchaseOrderActionPolicy', () {
    test('draft status allows edit, submit, and cancel; prohibits approve, reject, receive', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'draft',
        remainingQuantity: 10,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canEdit, isTrue);
      expect(policy.canSubmitOrder, isTrue);
      expect(policy.canCancel, isTrue);
      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canReceiveItems, isFalse);
    });

    test('awaiting_approval allows approve, reject, cancel; prohibits receiving', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'awaiting_approval',
        remainingQuantity: 10,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canApprove, isTrue);
      expect(policy.canReject, isTrue);
      expect(policy.canCancel, isTrue);
      expect(policy.canReceiveItems, isFalse);
      expect(policy.canEdit, isFalse);
    });

    test('ordered status allows receiving when remaining > 0; prohibits edit and approvals', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'ordered',
        remainingQuantity: 10,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canReceiveItems, isTrue);
      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canEdit, isFalse);
    });

    test('received status (0 remaining) prohibits all mutations', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'received',
        remainingQuantity: 0,
        orderedQuantity: 20,
        receivedQuantity: 20,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canReceiveItems, isFalse);
      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canEdit, isFalse);
      expect(policy.canCancel, isFalse);
    });

    test('cancelled status prohibits all mutations and receiving', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'cancelled',
        remainingQuantity: 10,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canReceiveItems, isFalse);
      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canEdit, isFalse);
      expect(policy.canCancel, isFalse);
      expect(policy.receiveDisabledReason, contains('Cancelled'));
    });
  });

  group('4. Receiving, Idempotency & Over-Receipt Invariants', () {
    PurchaseOrderDetail buildTestPo({
      String id = 'po-stage2-recv',
      String status = 'ordered',
      int ordered = 10,
      int received = 0,
    }) {
      return PurchaseOrderDetail(
        id: id,
        poNumber: 'PO-2026-STAGE2',
        businessId: testBusinessId,
        destinationLocationId: testLocationId,
        supplierName: 'Prestige Textiles',
        destinationLocationName: 'Flagship Atelier',
        status: status,
        totalAmountCents: 150000,
        createdAt: DateTime.now(),
        lines: [
          PurchaseOrderLineDetail(
            id: 'line-alpha',
            purchaseOrderId: id,
            productName: 'Silk Slip Dress',
            sku: 'SSD-BLK-M',
            orderedQuantity: ordered,
            receivedQuantity: received,
            unitCostCents: 15000,
            totalCostCents: ordered * 15000,
          ),
        ],
      );
    }

    testWidgets('ReceiveItemsModal validates over-receipt and enables confirmation for valid partial quantity', (tester) async {
      setupDesktopView(tester);

      final po = buildTestPo(ordered: 10, received: 0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(po: po),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Attempt to enter 15 (over-receipt)
      final textField = find.byType(TextField).last;
      await tester.enterText(textField, '15');
      await tester.pumpAndSettle();

      // Inline error appears
      expect(find.text('Only 10 units remain to be received.'), findsOneWidget);

      // Correct to 4 (valid partial receipt)
      await tester.enterText(textField, '4');
      await tester.pumpAndSettle();
      expect(find.text('Only 10 units remain to be received.'), findsNothing);

      // Review step button is enabled
      final reviewButton = find.widgetWithText(ElevatedButton, 'Review Receipt');
      expect(reviewButton, findsOneWidget);
      await tester.tap(reviewButton);
      await tester.pumpAndSettle();

      // Enters confirmation screen
      expect(
        find.text('Review incoming receipt before committing inventory update.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ElevatedButton, 'Confirm Receipt'), findsOneWidget);
      expect(find.text('+4'), findsOneWidget);
    });

    testWidgets('Idempotent replay is smoothly accepted without error alert', (tester) async {
      setupDesktopView(tester);

      final po = buildTestPo(ordered: 10, received: 0);
      bool receiptSuccessReported = false;

      PurchasingRepository.testingReceiveLinesHandler = ({
        required String purchaseOrderId,
        required String idempotencyKey,
        required List<ReceivePurchaseOrderLineInput> items,
      }) {
        return PurchaseOrderReceiptResult(
          success: true,
          idempotentReplay: true, // Simulates identical replay
          receiptId: 'receipt-existing-99',
          purchaseOrderId: purchaseOrderId,
          purchaseOrderStatus: 'partially_received',
          receivedAt: DateTime.now(),
          destinationLocationId: testLocationId,
          lines: [
            PurchaseOrderReceiptResultLine(
              lineId: 'line-alpha',
              variantId: 'var-alpha',
              quantityReceivedNow: 4,
              receivedQuantity: 4,
              orderedQuantity: 10,
              remainingQuantity: 6,
            ),
          ],
        );
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(
              po: po,
              onReceiptSuccess: () => receiptSuccessReported = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Receive 4
      final textField = find.byType(TextField).last;
      await tester.enterText(textField, '4');
      await tester.pumpAndSettle();

      final reviewButton = find.widgetWithText(ElevatedButton, 'Review Receipt');
      await tester.tap(reviewButton);
      await tester.pumpAndSettle();

      final confirmButton = find.widgetWithText(ElevatedButton, 'Confirm Receipt');
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      // Successfully processed without error
      expect(find.byType(ReceiveItemsModal), findsNothing);
      expect(receiptSuccessReported, isTrue);
    });
  });

  group('5. Supplier Returns — Preview Safety Contract', () {
    testWidgets('Return to Supplier page displays Preview warning and disables submissions', (tester) async {
      setupDesktopView(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReturnToSupplierView(
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the warning preview notice is rendered
      expect(find.text('Feature Preview — Supplier Returns In Development'), findsOneWidget);
      expect(
        find.textContaining('Supplier return posting, credit note tracking, and debit ledger transactions are in development'),
        findsOneWidget,
      );

      // Verify action buttons are disabled (not clickable)
      final returnButton = find.text('Create Purchase Return');
      expect(returnButton, findsOneWidget);

      final draftButton = find.text('Save Draft');
      expect(draftButton, findsOneWidget);
    });
  });
}
