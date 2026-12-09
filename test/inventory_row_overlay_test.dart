import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
  });

  Future<void> pumpInventoryView(
    WidgetTester tester, {
    required ProductRepository productRepo,
    required InventoryRepository inventoryRepo,
    required LocationRepository locationRepo,
    required CategoryRepository categoryRepo,
    required SupplierRepository supplierRepo,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
  }

  group('THREADSTOCK INVENTORY ROW OVERLAY FIX TESTS', () {
    testWidgets(
      'Verify idle, hover, selected, checkbox, and three-dot states produce ZERO dark/black/gray row overlay',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        await productRepo.publishProduct(
          productId: 'prod_overlay_test_1',
          businessId: 'test_biz',
          name: 'Classic Linen Shirt',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1500,
          retailPriceCents: 4500,
          sku: 'CLS-001',
          trackStockLevels: true,
          locationId: 'loc_1',
          openingStock: 50,
          lowStockThreshold: 10,
        );

        await pumpInventoryView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        // Verify product row is rendered
        expect(find.text('Classic Linen Shirt'), findsOneWidget);
        expect(find.text('CLS-001'), findsOneWidget);

        // Helper to check row Container decoration/color
        Color? getRowContainerColor() {
          final rowFinder = find
              .ancestor(
                of: find.text('Classic Linen Shirt'),
                matching: find.byType(Row),
              )
              .first;
          final containerFinder = find
              .ancestor(of: rowFinder, matching: find.byType(Container))
              .first;
          final containerWidget = tester.widget<Container>(containerFinder);
          return containerWidget.color;
        }

        // Helper to ensure NO dark/black/gray overlay exists on the row
        void assertNoDarkRowOverlay() {
          final color = getRowContainerColor();
          expect(
            color == null || color == Colors.transparent,
            isTrue,
            reason:
                'Row background must always resolve to transparent / normal table surface, found: $color',
          );
        }

        // 1. Row Idle
        assertNoDarkRowOverlay();

        // 2. Row Hover
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        final rowCenter = tester.getCenter(find.text('Classic Linen Shirt'));
        await gesture.moveTo(rowCenter);
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();

        // 3. Row Selected (clicking on the row)
        await tester.tap(find.text('Classic Linen Shirt'));
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();

        // 4. Checkbox selected
        final checkboxFinder = find.byIcon(Icons.check_box_outline_blank);
        expect(checkboxFinder, findsWidgets); // Header + row checkboxes
        final rowCheckbox = checkboxFinder.last;
        await tester.tap(rowCheckbox);
        await tester.pumpAndSettle();

        // Checkbox itself is checked (header + row)
        expect(find.byIcon(Icons.check_box_rounded), findsWidgets);
        // Row background is NOT tinted
        assertNoDarkRowOverlay();

        // 5. Checkbox hovered
        final checkboxCenter = tester.getCenter(
          find.byIcon(Icons.check_box_rounded).last,
        );
        await gesture.moveTo(checkboxCenter);
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();

        // 6. Three-dot hovered
        final threeDotFinder = find.byIcon(Icons.more_horiz_rounded).first;
        expect(threeDotFinder, findsOneWidget);
        final threeDotCenter = tester.getCenter(threeDotFinder);
        await gesture.moveTo(threeDotCenter);
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();

        // 7. Three-dot opened
        await tester.tap(threeDotFinder);
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();

        // Dismiss menu
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        assertNoDarkRowOverlay();
      },
    );
  });
}
