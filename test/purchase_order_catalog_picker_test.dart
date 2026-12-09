import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/create_purchase_order_view.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  const supplier1Id = '00000000-0000-4000-8000-000000000011';
  const supplier2Id = '00000000-0000-4000-8000-000000000012';
  const location1Id = '00000000-0000-4000-8000-000000000021';

  final testSuppliers = [
    Supplier(
      id: supplier1Id,
      businessId: testBusinessId,
      name: 'supplier1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
    Supplier(
      id: supplier2Id,
      businessId: testBusinessId,
      name: 'supplier2_unlinked',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  ];

  final List<StockLocation> testLocations = [
    StockLocation(
      id: location1Id,
      businessId: testBusinessId,
      name: 'Winst sai kalyan',
      locationType: 'warehouse',
      status: 'active',
    ),
  ];

  final product3Variants = [
    PurchasableVariant(
      variantId: 'var-prod3-blk-xs',
      productId: 'prod-3',
      productName: 'Product3',
      sku: 'BR-QWD-17032-BLK-XS',
      barcode: '8901234567890',
      color: 'Black',
      size: 'XS',
      costPrice: 450,
      retailPrice: 999,
      supplierId: supplier1Id,
      supplierName: 'supplier1',
      imageUrl: 'https://cdn.example.com/products/prod3-black.jpg',
      availableStock: 0, // Zero stock test
      productStatus: 'active',
      variantStatus: 'active',
    ),
    PurchasableVariant(
      variantId: 'var-prod3-blk-s',
      productId: 'prod-3',
      productName: 'Product3',
      sku: 'BR-QWD-17032-BLK-S',
      barcode: '8901234567891',
      color: 'Black',
      size: 'S',
      costPrice: 450,
      retailPrice: 999,
      supplierId: supplier1Id,
      supplierName: 'supplier1',
      imageUrl: 'https://cdn.example.com/products/prod3-black.jpg',
      availableStock: 15,
      productStatus: 'active',
      variantStatus: 'active',
    ),
    PurchasableVariant(
      variantId: 'var-prod3-wht-m',
      productId: 'prod-3',
      productName: 'Product3',
      sku: 'BR-QWD-17032-WHT-M',
      barcode: '8901234567892',
      color: 'White',
      size: 'M',
      costPrice: 480,
      retailPrice: 1099,
      supplierId: supplier1Id,
      supplierName: 'supplier1',
      imageUrl: 'https://cdn.example.com/products/prod3-white.jpg',
      availableStock: 0, // Missing balance test
      productStatus: 'active',
      variantStatus: 'active',
    ),
  ];

  final unlinkedProductVariants = [
    PurchasableVariant(
      variantId: 'var-prod4-red-l',
      productId: 'prod-4',
      productName: 'Product4 Unlinked',
      sku: 'PR4-RED-L',
      color: 'Red',
      size: 'L',
      costPrice: 600,
      retailPrice: 1299,
      supplierId: null,
      supplierName: null,
      availableStock: 5,
      productStatus: 'active',
      variantStatus: 'active',
    ),
  ];

  String? savedBizId;

  setUp(() {
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    SupplierRepository.setTestingSuppliers(testBusinessId, testSuppliers);
    LocationRepository.setLocationsForTesting(testBusinessId, testLocations);
    PurchasingRepository.setTestingPurchasableVariants([
      ...product3Variants,
      ...unlinkedProductVariants,
    ]);
  });

  tearDown(() {
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    SupplierRepository.clearLocalState();
    LocationRepository.clearTestingLocations();
    PurchasingRepository.clearTestingPurchasableVariants();
  });

  Widget buildTestView({String? initialSupplierName}) {
    return MaterialApp(
      home: Scaffold(
        body: CreatePurchaseOrderView(
          initialSupplierName: initialSupplierName ?? 'supplier1',
        ),
      ),
    );
  }

  group('PurchasableVariant Model Semantics', () {
    test('variantDisplay formats color and size correctly', () {
      final v = product3Variants.first;
      expect(v.variantDisplay, equals('Black / XS'));
      expect(v.productName, equals('Product3'));
      expect(v.sku, equals('BR-QWD-17032-BLK-XS'));
      expect(v.costPrice, equals(450));
    });

    test('Zero-stock variant is purchasable with stock 0', () {
      final v = product3Variants.first;
      expect(v.availableStock, equals(0));
      // Model retains valid variant and is not filtered out
      expect(v.variantStatus, equals('active'));
    });
  });

  group('Add Items to Purchase Order Picker Flow', () {
    testWidgets('Opens dialog and displays real variants for supplier1', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestView());
      await tester.pumpAndSettle();

      // Find "+ Add Items" button
      final addItemsBtn = find.text('+ Add Items');
      expect(addItemsBtn, findsOneWidget);

      await tester.tap(addItemsBtn);
      await tester.pumpAndSettle();

      // Dialog title
      expect(find.text('Add Items to Purchase Order'), findsOneWidget);
      expect(find.textContaining('Supplier: supplier1'), findsOneWidget);

      // Tab bar shows "Supplier Products (3)" and "All Catalog (4)"
      expect(find.text('Supplier Products (3)'), findsOneWidget);
      expect(find.text('All Catalog (4)'), findsOneWidget);

      // Product3 variants are displayed (not collapsed into single ambiguous product)
      expect(find.text('Product3'), findsNWidgets(3));
      expect(find.text('Black / XS'), findsOneWidget);
      expect(find.text('Black / S'), findsOneWidget);
      expect(find.text('White / M'), findsOneWidget);

      // SKUs are shown
      expect(find.textContaining('BR-QWD-17032-BLK-XS'), findsOneWidget);
      expect(find.textContaining('BR-QWD-17032-BLK-S'), findsOneWidget);
      expect(find.textContaining('BR-QWD-17032-WHT-M'), findsOneWidget);

      // Zero-stock variant shows Stock: 0 and is purchasable
      expect(find.text('Stock: 0'), findsNWidgets(2));
      expect(find.text('Cost: ₹450'), findsNWidgets(2));
    });

    testWidgets(
      'Search filters by product name, SKU, barcode, color, and size',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestView());
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();

        final searchField = find.widgetWithText(
          TextField,
          'Search product, SKU or barcode...',
        );
        expect(searchField, findsOneWidget);

        // Search by size "XS"
        await tester.enterText(searchField, 'XS');
        await tester.pumpAndSettle();

        expect(find.text('Black / XS'), findsOneWidget);
        expect(find.text('Black / S'), findsNothing);
        expect(find.text('White / M'), findsNothing);

        // Search by SKU substring
        await tester.enterText(searchField, 'WHT-M');
        await tester.pumpAndSettle();

        expect(find.text('White / M'), findsOneWidget);
        expect(find.text('Black / XS'), findsNothing);

        // Search non-existent
        await tester.enterText(searchField, 'NonExistentProduct');
        await tester.pumpAndSettle();

        expect(
          find.text('No products or SKUs match "NonExistentProduct"'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Multi-select adds selected variants as PO line items', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestView());
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Add Items'));
      await tester.pumpAndSettle();

      // Check the first two items
      // Tap row for Black / XS
      await tester.tap(find.text('Black / XS'));
      await tester.pumpAndSettle();

      // Tap row for Black / S
      await tester.tap(find.text('Black / S'));
      await tester.pumpAndSettle();

      expect(find.text('2 selected'), findsOneWidget);
      expect(find.text('Add Selected (2)'), findsOneWidget);

      // Tap Add Selected (2)
      await tester.tap(find.text('Add Selected (2)'));
      await tester.pumpAndSettle();

      // Dialog closed, lines added to PO Table
      expect(find.text('PO Line Items (2)'), findsOneWidget);
      expect(find.text('BR-QWD-17032-BLK-XS'), findsOneWidget);
      expect(find.text('BR-QWD-17032-BLK-S'), findsOneWidget);
    });

    testWidgets(
      'Supplier with no linked products displays helpful state and allows browsing All Catalog',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Open with supplier2_unlinked
        await tester.pumpWidget(
          buildTestView(initialSupplierName: 'supplier2_unlinked'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();

        // Must show informative empty state (Requirement 9)
        expect(
          find.text('No products are linked to supplier2_unlinked yet.'),
          findsOneWidget,
        );
        expect(
          find.text(
            'You can choose from your catalog and optionally link the products to this supplier for future purchase orders.',
          ),
          findsOneWidget,
        );
        expect(find.text('Browse All Catalog Products'), findsOneWidget);

        // Click [Browse All Catalog Products]
        await tester.tap(find.text('Browse All Catalog Products'));
        await tester.pumpAndSettle();

        // Now on "All Catalog (4)" tab
        expect(find.text('Product3'), findsWidgets);
        expect(find.text('Product4 Unlinked'), findsOneWidget);

        // Selecting unlinked product offers link checkbox (Requirement 11)
        await tester.tap(find.text('Product4 Unlinked'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Link selected products to supplier2_unlinked for future orders',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('Empty catalog shows appropriate empty state', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Set empty catalog
      PurchasingRepository.setTestingPurchasableVariants([]);

      await tester.pumpWidget(buildTestView());
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Add Items'));
      await tester.pumpAndSettle();

      // In Supplier tab with 0 items:
      expect(find.text('Browse All Catalog Products'), findsOneWidget);

      await tester.tap(find.text('Browse All Catalog Products'));
      await tester.pumpAndSettle();

      // In All Catalog tab with 0 total items (Requirement 19):
      expect(
        find.text("Your catalog doesn't have any purchasable products yet."),
        findsOneWidget,
      );
    });

    testWidgets(
      'Query failure displays error state with Retry button (not empty catalog)',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Set query error
        PurchasingRepository.setTestingError(
          Exception('Network failure: connection refused'),
        );

        await tester.pumpWidget(buildTestView());
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();

        // Error UI must be shown
        expect(find.text('Failed to load catalog products'), findsOneWidget);
        expect(find.textContaining('Network failure'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        // Empty state must NOT be shown
        expect(
          find.text("Your catalog doesn't have any purchasable products yet."),
          findsNothing,
        );

        // Now clear error, provide variants, and tap Retry
        PurchasingRepository.clearTestingPurchasableVariants();
        PurchasingRepository.setTestingPurchasableVariants(product3Variants);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        // Now catalog products are displayed
        expect(find.text('Failed to load catalog products'), findsNothing);
        expect(find.text('Product3'), findsNWidgets(3));
      },
    );

    testWidgets('Permission failure displays error state with Retry button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Set permission denied error
      PurchasingRepository.setTestingError(
        Exception('Permission denied: purchasing.view required'),
      );

      await tester.pumpWidget(buildTestView());
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Add Items'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load catalog products'), findsOneWidget);
      expect(find.textContaining('Permission denied'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets(
      'Draft product and draft variant are purchasable and displayed',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final draftVariant = PurchasableVariant(
          variantId: 'var-draft-1',
          productId: 'prod-draft-1',
          productName: 'Draft Jacket',
          sku: 'DFT-JKT-01',
          color: 'Navy',
          size: 'L',
          costPrice: 800,
          retailPrice: 1600,
          availableStock: 0,
          productStatus: 'draft',
          variantStatus: 'draft',
        );

        PurchasingRepository.setTestingPurchasableVariants([draftVariant]);

        await tester.pumpWidget(buildTestView());
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();

        // Switch to All Catalog
        await tester.tap(find.text('Browse All Catalog Products'));
        await tester.pumpAndSettle();

        expect(find.text('Draft Jacket'), findsOneWidget);
        expect(find.text('Navy / L'), findsOneWidget);
        expect(find.textContaining('DFT-JKT-01'), findsOneWidget);
      },
    );
  });
}
