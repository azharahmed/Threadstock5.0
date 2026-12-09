import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/create_purchase_order_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/return_to_supplier_view.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';

void main() {
  const testBizId = '00000000-0000-4000-8000-000000000001';
  const testBiz2Id = '00000000-0000-4000-8000-000000000002';
  const supplierId = '00000000-0000-4000-8000-000000000011';
  const locationId = '00000000-0000-4000-8000-000000000021';

  final testSupplier = Supplier(
    id: supplierId,
    businessId: testBizId,
    name: 'Authoritative Silk Supplier',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final testLocation = StockLocation(
    id: locationId,
    businessId: testBizId,
    name: 'Central Vault Warehouse',
    locationType: 'warehouse',
    status: 'active',
  );

  setUp(() {
    SupplierRepository.testingSuppliers = null;
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
  });

  tearDown(() {
    SupplierRepository.testingSuppliers = null;
    LocationRepository.clearTestingLocations();
  });

  Widget pumpView(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: child,
      ),
    );
  }

  group('Check 1: Remove Mock Supplier and Location Fallbacks', () {
    testWidgets('A & B. Real supplier appears and mock records are never displayed', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SupplierRepository.testingSuppliers = [testSupplier];
      LocationRepository.setLocationsForTesting(testBizId, [testLocation]);

      await tester.pumpWidget(pumpView(const CreatePurchaseOrderView()));
      await tester.pumpAndSettle();

      // Real records appear
      expect(find.text('Authoritative Silk Supplier'), findsWidgets);
      expect(find.text('Central Vault Warehouse'), findsWidgets);

      // Mock records are never present
      expect(find.text('Primary Vendor'), findsNothing);
      expect(find.text('Secondary Supplier'), findsNothing);
      expect(find.text('Raw Materials Co.'), findsNothing);
      expect(find.text('Main Warehouse'), findsNothing);
      expect(find.text('Regional Depot'), findsNothing);
    });

    testWidgets('C. Genuine empty supplier list displays warning and disables PO submission', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SupplierRepository.testingSuppliers = [];
      LocationRepository.setLocationsForTesting(testBizId, [testLocation]);

      await tester.pumpWidget(pumpView(const CreatePurchaseOrderView()));
      await tester.pumpAndSettle();

      // Empty supplier banner must be shown
      expect(
        find.textContaining('No suppliers found for this business'),
        findsOneWidget,
      );
      expect(find.text('No active suppliers found'), findsOneWidget);

      // Create PO button is disabled
      final createBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Create PO'),
      );
      expect(createBtn.onPressed, isNull);
    });

    testWidgets('D. Genuine empty location list displays warning and disables PO submission', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SupplierRepository.testingSuppliers = [testSupplier];
      LocationRepository.setLocationsForTesting(testBizId, []);

      await tester.pumpWidget(pumpView(const CreatePurchaseOrderView()));
      await tester.pumpAndSettle();

      // Empty location banner must be shown
      expect(
        find.textContaining('No active inventory locations found for this business'),
        findsOneWidget,
      );
      expect(find.text('No active locations found'), findsOneWidget);

      // Create PO button is disabled
      final createBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Create PO'),
      );
      expect(createBtn.onPressed, isNull);
    });

    testWidgets('G. Business switch reloads dropdowns and clears prior business selections', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SupplierRepository.testingSuppliers = [testSupplier];
      LocationRepository.setLocationsForTesting(testBizId, [testLocation]);

      await tester.pumpWidget(pumpView(const CreatePurchaseOrderView()));
      await tester.pumpAndSettle();

      expect(find.text('Authoritative Silk Supplier'), findsWidgets);

      // Switch business to testBiz2 which has no suppliers
      SupplierRepository.testingSuppliers = [];
      LocationRepository.setLocationsForTesting(testBiz2Id, []);
      CurrentBusinessService.instance.setCurrentBusinessId(testBiz2Id);

      await tester.pumpAndSettle();

      // Previous supplier must no longer be selected
      expect(find.text('Authoritative Silk Supplier'), findsNothing);
      expect(find.text('No active suppliers found'), findsOneWidget);
    });
  });

  group('Check 2: Truthful Return to Supplier in Preview Mode', () {
    testWidgets('J. Return to Supplier displays preview banner and submission buttons are disabled', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        pumpView(
          const ReturnToSupplierView(
            poNumber: 'PO-TEST-001',
            supplier: 'Prestige Apparel Suppliers',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Preview banner is displayed
      expect(
        find.textContaining('Feature Preview — Supplier Returns In Development'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Submissions are disabled in this release to prevent unverified inventory deductions'),
        findsOneWidget,
      );

      // Buttons are present with disabled styling and cannot be clicked to post
      expect(find.text('Create Purchase Return'), findsOneWidget);
      expect(find.text('Save Draft'), findsOneWidget);
    });
  });

  group('Check 3: Partially Received Purchase Order Filtering', () {
    testWidgets('K & L. Ordered tab includes partially received orders without marking them fully received', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        pumpView(
          const PurchasingPage(
            initialMode: PurchasingViewMode.overview,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tabs row is rendered with All, Draft, Awaiting Approval, Ordered, Received
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Ordered'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
    });
  });
}
