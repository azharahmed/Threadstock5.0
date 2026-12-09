import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/inventory/domain/models/supplier_summary.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/suppliers/presentation/widgets/partner_directory_view.dart';

void main() {
  const businessId = '0a5bf60e-c2d9-4dda-a341-92609fdb3af0';
  const supplier1Id = 'supp-1111-1111-1111-111111111111';
  const supplier2Id = 'supp-2222-2222-2222-222222222222';
  const supplier3Id = 'supp-3333-3333-3333-333333333333';

  final supplier1 = Supplier(
    id: supplier1Id,
    businessId: businessId,
    name: 'supplier1',
    status: 'active',
  );

  final supplier2 = Supplier(
    id: supplier2Id,
    businessId: businessId,
    name: 'Supplier2',
    status: 'active',
  );

  final supplier3 = Supplier(
    id: supplier3Id,
    businessId: businessId,
    name: 'Supplier3',
    status: 'active',
  );

  tearDown(() {
    SupplierRepository.testingSuppliers = null;
    SupplierRepository.testingSupplierSummaries = null;
    PurchasingRepository.testingPurchaseOrdersHandler = null;
  });

  group('1. Status Mapping & Active/Inactive Purchasing States', () {
    test('canonical active purchasing states are recognized as active', () {
      expect(SupplierSummary.isStatusActive('awaiting_approval'), isTrue);
      expect(SupplierSummary.isStatusActive('pending_approval'), isTrue);
      expect(SupplierSummary.isStatusActive('pending'), isTrue);
      expect(SupplierSummary.isStatusActive('ordered'), isTrue);
      expect(SupplierSummary.isStatusActive('in_transit'), isTrue);
      expect(SupplierSummary.isStatusActive('partially_received'), isTrue);
    });

    test(
      'inactive purchasing states (draft, received, cancelled) are NOT active',
      () {
        expect(SupplierSummary.isStatusActive('draft'), isFalse);
        expect(SupplierSummary.isStatusActive('received'), isFalse);
        expect(SupplierSummary.isStatusActive('cancelled'), isFalse);
        expect(SupplierSummary.isStatusActive('rejected'), isFalse);
        expect(SupplierSummary.isStatusActive(null), isFalse);
      },
    );

    test('received state is correctly identified', () {
      expect(SupplierSummary.isStatusReceived('received'), isTrue);
      expect(SupplierSummary.isStatusReceived('ordered'), isFalse);
      expect(SupplierSummary.isStatusReceived('draft'), isFalse);
    });
  });

  group('2. SupplierSummary Aggregation Logic', () {
    test('supplier1: 1 received PO -> active = 0, received = 1, total = 1', () {
      final orders = [
        {
          'id': 'po-rec-1',
          'po_number': 'PO-REC001',
          'status': 'received',
          'supplier_id': supplier1Id,
          'total_amount_cents': 5000,
          'created_at': '2026-10-01T10:00:00Z',
          'lines': [
            {'quantity': 2, 'unit_cost_cents': 2500},
          ],
        },
      ];

      final summary = SupplierSummary.fromSupplierAndOrders(
        supplier: supplier1,
        orders: orders,
      );

      expect(summary.activePoCount, equals(0));
      expect(summary.receivedPoCount, equals(1));
      expect(summary.totalPoCount, equals(1));
      expect(summary.activePosLabel, equals('0 Active'));
      expect(summary.rating, isNull);
      expect(summary.ratingStatus, equals('Not rated'));
      expect(summary.preferred, isFalse);
      expect(summary.leadTime, equals('—'));
    });

    test('Supplier2: no POs -> active = 0, received = 0, total = 0', () {
      final summary = SupplierSummary.fromSupplierAndOrders(
        supplier: supplier2,
        orders: const [],
      );

      expect(summary.activePoCount, equals(0));
      expect(summary.receivedPoCount, equals(0));
      expect(summary.totalPoCount, equals(0));
      expect(summary.activePosLabel, equals('0 Active'));
      expect(summary.recentOrders, isEmpty);
      expect(summary.ratingStatus, equals('Not rated'));
      expect(summary.preferred, isFalse);
    });

    test(
      'Supplier3: 1 ordered PO (PO-73B27708, ₹100, 1 unit) -> active = 1',
      () {
        final orders = [
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'ordered',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000, // ₹100
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1, 'unit_cost_cents': 10000},
            ],
          },
        ];

        final summary = SupplierSummary.fromSupplierAndOrders(
          supplier: supplier3,
          orders: orders,
        );

        expect(summary.activePoCount, equals(1));
        expect(summary.receivedPoCount, equals(0));
        expect(summary.totalPoCount, equals(1));
        expect(summary.activePosLabel, equals('1 Active'));
        expect(summary.recentOrders.length, equals(1));

        final recent = summary.recentOrders.first;
        expect(recent.poNumber, equals('PO-73B27708'));
        expect(recent.status, equals('Ordered'));
        expect(recent.formattedUnits, equals('1 unit'));
        expect(recent.formattedTotal, equals('₹100'));
      },
    );

    test(
      'ordered -> received status transition changes active count 1 -> 0',
      () {
        final orderedState = [
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'ordered',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000,
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1},
            ],
          },
        ];

        final summaryBefore = SupplierSummary.fromSupplierAndOrders(
          supplier: supplier3,
          orders: orderedState,
        );
        expect(summaryBefore.activePoCount, equals(1));

        final receivedState = [
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'received',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000,
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1},
            ],
          },
        ];

        final summaryAfter = SupplierSummary.fromSupplierAndOrders(
          supplier: supplier3,
          orders: receivedState,
        );
        expect(summaryAfter.activePoCount, equals(0));
        expect(summaryAfter.receivedPoCount, equals(1));
      },
    );
  });

  group('3. PartnerDirectoryView Widget Integration', () {
    testWidgets(
      'displays active PO counts, recent order history, Not rated, and removes fake stars/preferred',
      (tester) async {
        final testOrders = [
          // supplier1 has 1 received order
          {
            'id': 'po-supp1-rec',
            'po_number': 'PO-SUPP1-01',
            'status': 'received',
            'supplier_id': supplier1Id,
            'total_amount_cents': 5000,
            'created_at': '2026-10-01T08:00:00Z',
            'lines': [
              {'quantity': 2},
            ],
          },
          // Supplier3 has 1 ordered order
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'ordered',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000, // ₹100
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1},
            ],
          },
        ];

        SupplierRepository.testingSuppliers = [supplier1, supplier2, supplier3];
        PurchasingRepository.testingPurchaseOrdersHandler = (bId) => testOrders;

        await tester.binding.setSurfaceSize(const Size(1400, 900));

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PartnerDirectoryView())),
        );

        await tester.pumpAndSettle();

        // 1. Table Active PO counts verification:
        // supplier1 -> 0 Active
        // Supplier2 -> 0 Active
        // Supplier3 -> 1 Active
        expect(
          find.text('0 Active'),
          findsAtLeastNWidgets(2),
        ); // supplier1 and Supplier2
        expect(find.text('1 Active'), findsAtLeastNWidgets(1)); // Supplier3 row

        // 2. Rating verification:
        // Must show 'Not rated', no fake 5-star icons
        expect(find.text('Not rated'), findsAtLeastNWidgets(1));
        expect(find.byIcon(Icons.star_rounded), findsNothing);

        // 3. Preferred verification:
        // No persisted preferred source -> Preferred Network tab count = 0
        expect(find.text('Preferred Network'), findsOneWidget);

        // Detail panel should NOT show 'Preferred' badge
        expect(find.text('Preferred'), findsNothing);

        // 4. Select Supplier3 in table to inspect right-side panel:
        final supplier3Finder = find.text('Supplier3');
        expect(supplier3Finder, findsWidgets);
        await tester.tap(supplier3Finder.first);
        await tester.pumpAndSettle();

        // Selected Supplier3 panel must NOT say "No active orders logged."
        expect(find.text('No active orders logged.'), findsNothing);

        // Selected Supplier3 panel must show real recent PO:
        // PO-73B27708, Ordered, 1 unit, ₹100
        expect(find.text('PO-73B27708'), findsOneWidget);
        expect(find.text('Ordered'), findsAtLeastNWidgets(1));
        expect(find.text('1 unit'), findsOneWidget);
        expect(find.text('₹100'), findsOneWidget);

        // 5. Select Supplier2 (no orders):
        final supplier2Finder = find.text('Supplier2');
        await tester.tap(supplier2Finder.first);
        await tester.pumpAndSettle();

        // Supplier2 panel must say "No active orders logged."
        expect(find.text('No active orders logged.'), findsOneWidget);
      },
    );

    testWidgets(
      'PO lifecycle invalidation automatically refreshes Supplier3 active count 1 -> 0 without page reload',
      (tester) async {
        List<Map<String, dynamic>> currentOrders = [
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'ordered',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000,
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1},
            ],
          },
        ];

        SupplierRepository.testingSuppliers = [supplier3];
        PurchasingRepository.testingPurchaseOrdersHandler = (bId) =>
            currentOrders;

        await tester.binding.setSurfaceSize(const Size(1400, 900));

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PartnerDirectoryView())),
        );

        await tester.pumpAndSettle();

        // Initially Supplier3 has 1 Active
        expect(find.text('1 Active'), findsAtLeastNWidgets(1));

        // Simulate PO being received via purchasing action (ordered -> received)
        currentOrders = [
          {
            'id': '73b27708-aaaa-bbbb-cccc-dddddddddddd',
            'po_number': 'PO-73B27708',
            'status': 'received',
            'supplier_id': supplier3Id,
            'total_amount_cents': 10000,
            'created_at': '2026-10-10T12:00:00Z',
            'lines': [
              {'quantity': 1},
            ],
          },
        ];

        // Dispatch inventory/PO change event
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();

        // Supplier3 active count automatically updates from 1 -> 0 Active without page reload
        expect(find.text('1 Active'), findsNothing);
        expect(find.text('0 Active'), findsAtLeastNWidgets(1));

        // Recent order status reflects Received
        expect(find.text('Received'), findsAtLeastNWidgets(1));
      },
    );
  });
}
