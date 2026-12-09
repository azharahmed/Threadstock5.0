import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  group('THREADSTOCK — SEMANTICS & PARENT DATA STABILITY REGRESSION', () {
    testWidgets(
      '1. Overview page with Semantics enabled and resizing has zero assertions',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final oldOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = oldOnError);

        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: OverviewPage())),
        );
        await tester.pumpAndSettle();
        expect(find.byType(OverviewPage), findsOneWidget);

        // Trigger 1: Resize overview to tablet width
        tester.view.physicalSize = const Size(900, 900);
        await tester.pumpAndSettle();

        // Trigger 2: Resize overview to narrow width
        tester.view.physicalSize = const Size(600, 900);
        await tester.pumpAndSettle();

        // Trigger 3: Resize back to full desktop
        tester.view.physicalSize = const Size(1400, 900);
        await tester.pumpAndSettle();

        expect(errors, isEmpty);
        handle.dispose();
      },
    );

    testWidgets(
      '2. Customers page with Semantics enabled has zero assertions',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final oldOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = oldOnError);

        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CustomersView), findsOneWidget);
        expect(errors, isEmpty);
        handle.dispose();
      },
    );

    testWidgets(
      '3. Inventory select, unselect, filter, sort transition with Semantics enabled',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final oldOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = oldOnError);

        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        await productRepo.publishProduct(
          productId: 'prod_2',
          businessId: 'test_biz',
          name: 'Product2 Denim',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1500,
          retailPriceCents: 3500,
          sku: 'SKU-002',
          trackStockLevels: true,
        );

        await productRepo.publishProduct(
          productId: 'prod_3',
          businessId: 'test_biz',
          name: 'Product3 Silk',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 2000,
          retailPriceCents: 4500,
          sku: 'SKU-003',
          trackStockLevels: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InventoryProductsView(
                businessId: 'test_biz',
                productRepository: productRepo,
                inventoryRepository: inventoryRepo,
                locationRepository: locationRepo,
                categoryRepository: categoryRepo,
                supplierRepository: supplierRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial load: no product selected -> full width table, no selected product drawer
        expect(find.text('Select a product'), findsNothing);
        expect(find.text('Selected Product'), findsNothing);

        // 2. Focus Product3 Silk -> table remains in stable Row->Expanded + Selected Product panel appears
        await tester.tap(find.text('Product3 Silk'));
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsOneWidget);
        expect(find.text('SKU: SKU-003  •  General'), findsOneWidget);

        // 3. Clear focus by tapping close button -> returns to full-width table cleanly
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsNothing);

        // 4. Checkbox selection does not trigger detail drawer
        final checkbox1 = find.byIcon(Icons.check_box_outline_blank).at(1);
        await tester.tap(checkbox1);
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsNothing);

        // Deselect checkbox
        final checkboxChecked = find.byIcon(Icons.check_box_rounded).first;
        await tester.tap(checkboxChecked);
        await tester.pumpAndSettle();

        // 5. Sorting transitions
        await tester.tap(find.text('Product'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Available'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Status'));
        await tester.pumpAndSettle();

        // 6. Focus Product2 Denim after sorting
        await tester.tap(find.text('Product2 Denim'));
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsOneWidget);

        // Close again
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Selected Product'), findsNothing);

        expect(errors, isEmpty);
        handle.dispose();
      },
    );

    testWidgets('4. Sales page with Semantics enabled has zero assertions', (
      tester,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final oldOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = oldOnError);

      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SalesPage())),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SalesPage), findsOneWidget);
      expect(errors, isEmpty);
      handle.dispose();
    });
  });
}
