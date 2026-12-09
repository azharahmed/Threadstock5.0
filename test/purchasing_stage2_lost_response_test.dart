import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';

void main() {
  const testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';
  const testLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

  late String? savedBizId;
  late Directory testTempDir;

  setUp(() {
    testTempDir = Directory.systemTemp.createTempSync('ts_po_lost_resp_');
    AppPreferencesService.customPrefsFilePathForTesting =
        '${testTempDir.path}/preferences.json';
    AppPreferencesService.instance.reset();
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
        '${testTempDir.path}/pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.clearForTesting();
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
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

  PurchaseOrderDetail buildTestPo({
    String id = 'po-lost-resp-001',
    String poNumber = 'PO-LOST-001',
    int ordered = 10,
    int received = 0,
  }) {
    return PurchaseOrderDetail(
      id: id,
      poNumber: poNumber,
      businessId: testBusinessId,
      destinationLocationId: testLocationId,
      supplierName: 'Heritage Silk Weavers',
      destinationLocationName: 'Main Atelier',
      status: 'ordered',
      totalAmountCents: 50000,
      createdAt: DateTime.now(),
      lines: [
        PurchaseOrderLineDetail(
          id: 'line-lost-01',
          purchaseOrderId: id,
          productName: 'Raw Silk Tunic',
          sku: 'RST-IVY-M',
          orderedQuantity: ordered,
          receivedQuantity: received,
          unitCostCents: 5000,
          totalCostCents: ordered * 5000,
        ),
      ],
    );
  }

  group('Check 2: Committed Receipt with Lost Client Response Recovery', () {
    testWidgets('Preserves idempotency key across network drop and completes on retry', (tester) async {
      setupDesktopView(tester);

      final po = buildTestPo();
      int callAttempt = 0;
      final capturedKeys = <String>[];
      bool invalidationFired = false;

      void onInvalidate() => invalidationFired = true;
      InventoryChangeNotifier.instance.addListener(onInvalidate);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(onInvalidate));

      PurchasingRepository.testingReceiveLinesHandler = ({
        required String purchaseOrderId,
        required String idempotencyKey,
        required List<ReceivePurchaseOrderLineInput> items,
      }) {
        callAttempt++;
        capturedKeys.add(idempotencyKey);

        if (callAttempt == 1) {
          // Simulation: PostgreSQL committed the transaction, but network dropped before client received response
          throw const PurchasingNetworkException(
            userMessage: 'Network error while connecting to purchasing service. Please check your connection.',
          );
        }

        // On retry with the exact same key, backend returns idempotent replay safely
        return PurchaseOrderReceiptResult(
          success: true,
          idempotentReplay: true,
          receiptId: 'rcpt-committed-001',
          purchaseOrderId: purchaseOrderId,
          purchaseOrderStatus: 'partially_received',
          receivedAt: DateTime.now(),
          destinationLocationId: testLocationId,
          lines: [
            PurchaseOrderReceiptResultLine(
              lineId: 'line-lost-01',
              variantId: 'var-01',
              quantityReceivedNow: 4,
              receivedQuantity: 4,
              orderedQuantity: 10,
              remainingQuantity: 6,
            ),
          ],
        );
      };

      bool successReported = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(
              po: po,
              onReceiptSuccess: () => successReported = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter 4 units to receive
      final textField = find.byType(TextField).last;
      await tester.enterText(textField, '4');
      await tester.pumpAndSettle();

      // Step 1 -> Step 2
      final reviewButton = find.widgetWithText(ElevatedButton, 'Review Receipt');
      await tester.tap(reviewButton);
      await tester.pumpAndSettle();

      // Attempt 1: Confirm Receipt (Simulates network drop)
      final confirmButton = find.widgetWithText(ElevatedButton, 'Confirm Receipt');
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      // 1. First attempt failed due to simulated network drop
      expect(callAttempt, equals(1));
      expect(find.byType(ReceiveItemsModal), findsOneWidget);
      expect(
        find.textContaining('Network error while connecting to purchasing service'),
        findsOneWidget,
      );
      expect(successReported, isFalse);
      expect(invalidationFired, isFalse);

      // Attempt 2: User taps Confirm Receipt again (Retry)
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      // 2. Second attempt used the EXACT SAME idempotency UUID
      expect(callAttempt, equals(2));
      expect(capturedKeys.length, equals(2));
      expect(capturedKeys[0], equals(capturedKeys[1])); // Crucial check: identical operation UUID!

      // 3. Modal closed and reported success via idempotent replay
      expect(find.byType(ReceiveItemsModal), findsNothing);
      expect(successReported, isTrue);
      expect(invalidationFired, isTrue);
    });

    testWidgets('Independent subsequent receipt generates fresh idempotency UUID', (tester) async {
      setupDesktopView(tester);

      final po = buildTestPo(received: 4); // 6 remaining
      final sessionKeys = <String>[];

      PurchasingRepository.testingReceiveLinesHandler = ({
        required String purchaseOrderId,
        required String idempotencyKey,
        required List<ReceivePurchaseOrderLineInput> items,
      }) {
        sessionKeys.add(idempotencyKey);
        return PurchaseOrderReceiptResult(
          success: true,
          idempotentReplay: false,
          receiptId: 'rcpt-next-002',
          purchaseOrderId: purchaseOrderId,
          purchaseOrderStatus: 'received',
          receivedAt: DateTime.now(),
          destinationLocationId: testLocationId,
          lines: const [],
        );
      };

      // Open modal for second receipt session
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(po: po),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final textField = find.byType(TextField).last;
      await tester.enterText(textField, '6');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Receipt'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      expect(sessionKeys.length, equals(1));
      // Fresh UUID generated for independent subsequent session
      expect(sessionKeys[0], isNotEmpty);
      expect(sessionKeys[0].length, equals(36));
    });
  });
}
