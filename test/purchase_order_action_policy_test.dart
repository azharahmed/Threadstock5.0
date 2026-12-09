import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/purchase_order_detail_view.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  late String? savedBizId;

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    PurchasingRepository.clearTestingPurchasableVariants();
  });

  void setupDesktopView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('PurchaseOrderActionPolicy Domain Matrix', () {
    test('1. Draft status action invariants', () {
      final policyWithManage = PurchaseOrderActionPolicy.actionsFor(
        status: 'draft',
        remainingQuantity: 50,
        orderedQuantity: 50,
        receivedQuantity: 0,
        hasManagePermission: true,
      );

      expect(policyWithManage.canApprove, isFalse);
      expect(policyWithManage.canReject, isFalse);
      expect(policyWithManage.canReceiveItems, isFalse);
      expect(policyWithManage.canEdit, isTrue);
      expect(policyWithManage.canSubmitOrder, isTrue);
      expect(policyWithManage.canCancel, isTrue);

      final policyWithoutManage = PurchaseOrderActionPolicy.actionsFor(
        status: 'draft',
        remainingQuantity: 50,
        orderedQuantity: 50,
        receivedQuantity: 0,
        hasManagePermission: false,
      );

      expect(policyWithoutManage.canEdit, isFalse);
      expect(policyWithoutManage.canSubmitOrder, isFalse);
    });

    test('2. Awaiting Approval status action invariants', () {
      final policyWithManage = PurchaseOrderActionPolicy.actionsFor(
        status: 'awaiting_approval',
        remainingQuantity: 100,
        orderedQuantity: 100,
        receivedQuantity: 0,
        hasManagePermission: true,
      );

      expect(policyWithManage.canApprove, isTrue);
      expect(policyWithManage.canReject, isTrue);
      expect(policyWithManage.canReceiveItems, isFalse);

      final policyWithoutManage = PurchaseOrderActionPolicy.actionsFor(
        status: 'awaiting_approval',
        remainingQuantity: 100,
        orderedQuantity: 100,
        receivedQuantity: 0,
        hasManagePermission: false,
      );

      expect(policyWithoutManage.canApprove, isFalse);
      expect(policyWithoutManage.canReject, isFalse);
    });

    test('3. Ordered status action invariants', () {
      final policyWithReceive = PurchaseOrderActionPolicy.actionsFor(
        status: 'ordered',
        remainingQuantity: 100,
        orderedQuantity: 100,
        receivedQuantity: 0,
        hasReceivePermission: true,
      );

      expect(policyWithReceive.canApprove, isFalse);
      expect(policyWithReceive.canReject, isFalse);
      expect(policyWithReceive.canReceiveItems, isTrue);

      final policyWithoutReceive = PurchaseOrderActionPolicy.actionsFor(
        status: 'ordered',
        remainingQuantity: 100,
        orderedQuantity: 100,
        receivedQuantity: 0,
        hasReceivePermission: false,
        hasManagePermission: false,
      );

      expect(policyWithoutReceive.canReceiveItems, isFalse);
    });

    test('4. In Transit status action invariants', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'in_transit',
        remainingQuantity: 80,
        orderedQuantity: 100,
        receivedQuantity: 20,
        hasReceivePermission: true,
      );

      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canReceiveItems, isTrue);
    });

    test('5. Partially Received status action invariants', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'partially_received',
        remainingQuantity: 40,
        orderedQuantity: 100,
        receivedQuantity: 60,
        hasReceivePermission: true,
        hasManagePermission: true,
      );

      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canReceiveItems, isTrue);
      expect(policy.canReturnToSupplier, isTrue);
    });

    test(
      '6. Received status action invariants (LIVE PO-8E62C7F6 REGRESSION)',
      () {
        // Even with highest manage and receive privileges, received PO MUST NOT expose mutations
        final policy = PurchaseOrderActionPolicy.actionsFor(
          status: 'received',
          remainingQuantity: 0,
          orderedQuantity: 100,
          receivedQuantity: 100,
          hasManagePermission: true,
          hasReceivePermission: true,
        );

        expect(
          policy.canApprove,
          isFalse,
          reason: 'Received PO must NEVER allow approve',
        );
        expect(
          policy.canReject,
          isFalse,
          reason: 'Received PO must NEVER allow reject',
        );
        expect(
          policy.canReceiveItems,
          isFalse,
          reason: 'Received PO must NEVER allow receive',
        );
        expect(policy.canViewDetails, isTrue);
        expect(policy.canReturnToSupplier, isTrue);
        expect(policy.statusInconsistencyWarning, isNull);
      },
    );

    test('7. Cancelled status action invariants', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'cancelled',
        remainingQuantity: 100,
        orderedQuantity: 100,
        receivedQuantity: 0,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canReceiveItems, isFalse);
      expect(policy.canViewDetails, isTrue);
    });

    test('8. Status normalization handles aliases safely', () {
      expect(
        PurchaseOrderActionPolicy.normalizeStatus('pending_approval'),
        'awaiting_approval',
      );
      expect(
        PurchaseOrderActionPolicy.normalizeStatus('pending'),
        'awaiting_approval',
      );
      expect(
        PurchaseOrderActionPolicy.normalizeStatus('arrived'),
        'in_transit',
      );
      expect(
        PurchaseOrderActionPolicy.normalizeStatus('rejected'),
        'cancelled',
      );
    });

    test('9. Permissions are secondary to status', () {
      final policy = PurchaseOrderActionPolicy.actionsFor(
        status: 'received',
        remainingQuantity: 0,
        orderedQuantity: 100,
        receivedQuantity: 100,
        hasManagePermission: true,
        hasReceivePermission: true,
      );

      expect(policy.canApprove, isFalse);
      expect(policy.canReject, isFalse);
      expect(policy.canReceiveItems, isFalse);
    });

    test(
      '10. Data contract inconsistency alert when status is received with remaining > 0',
      () {
        final inconsistentPolicy = PurchaseOrderActionPolicy.actionsFor(
          status: 'received',
          remainingQuantity: 15,
          orderedQuantity: 100,
          receivedQuantity: 85,
          hasManagePermission: true,
        );

        expect(inconsistentPolicy.statusInconsistencyWarning, isNotNull);
        expect(
          inconsistentPolicy.statusInconsistencyWarning,
          contains('Data contract inconsistency'),
        );
        // Inconsistency must NEVER quietly enable approval
        expect(inconsistentPolicy.canApprove, isFalse);
        expect(inconsistentPolicy.canReject, isFalse);
      },
    );
  });

  group('Widget Tests: Right-Side Panel Action State & Consistency', () {
    testWidgets(
      'PO-8E62C7F6 in Right-Side Panel does NOT show Approve/Reject/Receive',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrdersHandler = (businessId) {
          return [
            {
              'id': 'po-8e62c7f6',
              'po_number': 'PO-8E62C7F6',
              'status': 'received',
              'total_amount_cents': 15000000,
              'created_at': '2026-10-09T08:00:00Z',
              'expected_delivery_date': '2026-10-10',
              'reference': 'REF-LIVE-PO',
              'notes': 'Fully received live batch.',
              'created_by': 'user-101',
              'profiles': {'id': 'user-101', 'full_name': 'Azhar Ahmed'},
              'suppliers': {'name': 'supplier1'},
              'locations': {'name': 'Winst sai kalyan'},
              'purchase_order_lines': [
                {
                  'id': 'line-product3',
                  'product_name': 'Product3',
                  'sku': 'BR-QWD-17032-BLK-XS',
                  'quantity': 100,
                  'received_quantity': 100,
                  'product_id': 'prod-3',
                  'variant_id': 'var-3-black-xs',
                },
              ],
            },
          ];
        };

        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) {
          return PurchaseOrderDetail(
            id: id,
            poNumber: 'PO-8E62C7F6',
            businessId: testBusinessId,
            supplierName: 'supplier1',
            destinationLocationName: 'Winst sai kalyan',
            status: 'received',
            expectedDeliveryDate: '2026-10-10',
            reference: 'REF-LIVE-PO',
            notes: 'Fully received live batch.',
            totalAmountCents: 15000000,
            createdBy: 'Azhar Ahmed',
            createdAt: DateTime.parse('2026-10-09T08:00:00Z'),
            lines: [
              PurchaseOrderLineDetail(
                id: 'line-product3',
                purchaseOrderId: id,
                productName: 'Product3',
                sku: 'BR-QWD-17032-BLK-XS',
                orderedQuantity: 100,
                receivedQuantity: 100,
                unitCostCents: 150000,
                totalCostCents: 15000000,
                imageUrl: 'https://cdn.threadstock.com/product3-black.webp',
              ),
            ],
          );
        };

        await tester.pumpWidget(const MaterialApp(home: PurchasingPage()));
        await tester.pumpAndSettle();

        // Verify Header & PO details in side panel
        expect(find.text('PO-8E62C7F6 Details'), findsOneWidget);
        expect(find.text('Ordered Units'), findsOneWidget);
        expect(find.text('Received Units'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('po_detail_panel')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        ); // 0 remaining units
        expect(
          find.text('Azhar Ahmed'),
          findsOneWidget,
        ); // Real created by actor

        // CRITICAL ASSERTION: Approve and Reject must NOT be present on received PO!
        expect(find.text('Approve Purchase Order'), findsNothing);
        expect(find.text('Reject PO'), findsNothing);
        expect(find.text('Receive Purchase Order'), findsNothing);

        // Safe view action is present
        expect(find.text('View Full Purchase Order'), findsOneWidget);
      },
    );

    testWidgets(
      'Do Not Trust Tab: Received PO under "All" tab still suppresses Approve/Reject',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrdersHandler = (businessId) {
          return [
            {
              'id': 'po-rec-tab',
              'po_number': 'PO-8E62C7F6',
              'status': 'received',
              'total_amount_cents': 15000000,
              'created_at': '2026-10-09T08:00:00Z',
              'expected_delivery_date': '2026-10-10',
              'reference': 'REF-TAB',
              'notes': 'Tab invariant check.',
              'created_by': 'user-101',
              'profiles': {'id': 'user-101', 'full_name': 'Store Manager'},
              'suppliers': {'name': 'supplier1'},
              'locations': {'name': 'Main Branch'},
              'purchase_order_lines': [
                {
                  'id': 'line-1',
                  'product_name': 'Product3',
                  'sku': 'BR-QWD-17032-BLK-XS',
                  'quantity': 100,
                  'received_quantity': 100,
                },
              ],
            },
          ];
        };

        await tester.pumpWidget(const MaterialApp(home: PurchasingPage()));
        await tester.pumpAndSettle();

        // "All" tab is active (index 0)
        expect(find.text('All'), findsOneWidget);

        // Verify actions remain suppressed under "All" tab
        expect(find.text('Approve Purchase Order'), findsNothing);
        expect(find.text('Reject PO'), findsNothing);
        expect(find.text('Receive Purchase Order'), findsNothing);
      },
    );

    testWidgets(
      'Awaiting Approval PO shows Approve and Reject actions in Side Panel',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrdersHandler = (businessId) {
          return [
            {
              'id': 'po-awaiting',
              'po_number': 'PO-AWAITING-01',
              'status': 'awaiting_approval',
              'total_amount_cents': 5000000,
              'created_at': '2026-10-09T08:00:00Z',
              'expected_delivery_date': '2026-10-15',
              'reference': 'REF-APPR',
              'notes': 'Needs manager review.',
              'created_by': null,
              'suppliers': {'name': 'supplier1'},
              'locations': {'name': 'Central Depot'},
              'purchase_order_lines': [
                {
                  'id': 'line-1',
                  'product_name': 'Product1',
                  'sku': 'SKU-001',
                  'quantity': 50,
                  'received_quantity': 0,
                },
              ],
            },
          ];
        };

        await tester.pumpWidget(const MaterialApp(home: PurchasingPage()));
        await tester.pumpAndSettle();

        // Verify Approve and Reject buttons appear for awaiting_approval
        expect(find.text('Approve Purchase Order'), findsOneWidget);
        expect(find.text('Reject PO'), findsOneWidget);
        expect(find.text('Receive Purchase Order'), findsNothing);
      },
    );

    testWidgets(
      'Partially Received PO shows Receive Remaining Items and Return to Supplier',
      (tester) async {
        setupDesktopView(tester);

        PurchasingRepository.testingPurchaseOrdersHandler = (businessId) {
          return [
            {
              'id': 'po-partial',
              'po_number': 'PO-PARTIAL-01',
              'status': 'partially_received',
              'total_amount_cents': 8000000,
              'created_at': '2026-10-09T08:00:00Z',
              'expected_delivery_date': '2026-10-12',
              'reference': 'REF-PARTIAL',
              'notes': '40 units remaining.',
              'created_by': null,
              'suppliers': {'name': 'supplier1'},
              'locations': {'name': 'Central Depot'},
              'purchase_order_lines': [
                {
                  'id': 'line-1',
                  'product_name': 'Product3',
                  'sku': 'BR-QWD-17032-BLK-XS',
                  'quantity': 100,
                  'received_quantity': 60,
                },
              ],
            },
          ];
        };

        await tester.pumpWidget(const MaterialApp(home: PurchasingPage()));
        await tester.pumpAndSettle();

        // Verify Receive Remaining Items is visible in side panel
        expect(find.text('Receive Remaining Items'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('po_detail_panel')),
            matching: find.text('Return to Supplier'),
          ),
          findsOneWidget,
        );
        // Approve and Reject are NOT present
        expect(find.text('Approve Purchase Order'), findsNothing);
        expect(find.text('Reject PO'), findsNothing);
      },
    );
  });

  group('Side Panel vs Full Detail Consistency with Shared Fixture', () {
    testWidgets(
      'Full Detail and Side Panel agree on status, units, and action rules',
      (tester) async {
        setupDesktopView(tester);

        final sharedPoDetail = PurchaseOrderDetail(
          id: 'po-8e62c7f6',
          poNumber: 'PO-8E62C7F6',
          businessId: testBusinessId,
          supplierName: 'supplier1',
          destinationLocationName: 'Winst sai kalyan',
          status: 'received',
          expectedDeliveryDate: '2026-10-10',
          reference: 'REF-SHARED-100',
          notes: 'Consistent lifecycle between views.',
          totalAmountCents: 15000000,
          createdBy: 'Azhar Ahmed',
          createdAt: DateTime.parse('2026-10-09T08:00:00Z'),
          lines: [
            PurchaseOrderLineDetail(
              id: 'line-product3',
              purchaseOrderId: 'po-8e62c7f6',
              productName: 'Product3',
              sku: 'BR-QWD-17032-BLK-XS',
              color: 'Black',
              size: 'XS',
              orderedQuantity: 100,
              receivedQuantity: 100,
              unitCostCents: 150000,
              totalCostCents: 15000000,
              imageUrl: 'https://cdn.threadstock.com/product3-black.webp',
            ),
          ],
        );

        PurchasingRepository.testingPurchaseOrderDetailHandler = (id) =>
            sharedPoDetail;
        PurchasingRepository.testingReceiptHistoryHandler = (id) => [];

        // Test Full Detail View
        await tester.pumpWidget(
          MaterialApp(
            home: PurchaseOrderDetailView(purchaseOrderId: sharedPoDetail.id),
          ),
        );
        await tester.pumpAndSettle();

        // Detail assertions
        expect(find.text('Received'), findsWidgets);
        expect(find.text('PO-8E62C7F6'), findsWidgets);
        expect(find.text('Receive Items'), findsOneWidget);

        // Mutation actions are absent in Full Detail
        expect(find.text('Approve'), findsNothing);
        expect(find.text('Reject'), findsNothing);

        // Shared policy evaluated on the same fixture produces identical action visibility
        final detailPolicy = PurchaseOrderActionPolicy.forDetail(
          sharedPoDetail,
        );
        expect(detailPolicy.canApprove, isFalse);
        expect(detailPolicy.canReject, isFalse);
        expect(detailPolicy.canReceiveItems, isFalse);
        expect(detailPolicy.remainingQuantity, 0);
        expect(detailPolicy.orderedQuantity, 100);
        expect(detailPolicy.receivedQuantity, 100);
      },
    );

    test(
      'Product Image Resolver resolves identical image for Product3 variant',
      () {
        final media = <ProductImageItem>[
          ProductImageItem(
            id: 'media-black',
            name: 'product3-black.webp',
            size: 1024,
            createdAt: DateTime.parse('2026-10-09T08:00:00Z'),
            storagePath: 'product-media/product3-black.webp',
            remoteUrl: 'https://cdn.threadstock.com/product3-black.webp',
            colorOptionValueId: 'opt-val-black',
            isPrimary: false,
          ),
          ProductImageItem(
            id: 'media-general',
            name: 'product3-general.webp',
            size: 1024,
            createdAt: DateTime.parse('2026-10-09T08:00:00Z'),
            storagePath: 'product-media/product3-general.webp',
            remoteUrl: 'https://cdn.threadstock.com/product3-general.webp',
            isPrimary: true,
          ),
        ];

        final resolvedUrl = ProductImageResolver.resolveVariantImageUrl(
          images: media,
          colorOptionValueId: 'opt-val-black',
          colorName: 'Black',
        );

        // Resolves exact color-specific media first
        expect(resolvedUrl, 'https://cdn.threadstock.com/product3-black.webp');
      },
    );
  });
}
