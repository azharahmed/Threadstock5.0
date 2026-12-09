import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/core/business/current_business_service.dart';

void main() {
  const bizId = 'test_biz';
  final locWinst = StockLocation(
    id: 'loc_main',
    businessId: bizId,
    name: 'Winst sai kalyan',
    city: 'Bangalore',
    locationType: 'warehouse',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    LocationRepository.setMockLocations(bizId, [locWinst]);
    CurrentBusinessService.instance.setCurrentLocationId('loc_main');
  });

  group('THREADSTOCK INVENTORY FINAL ALIGNMENT & 12-COLUMN GRID TESTS', () {
    Future<void> pumpInventoryAtWidth(
      WidgetTester tester, {
      required double width,
      double height = 900,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final productRepo = ProductRepository();
      final inventoryRepo = InventoryRepository();
      final locationRepo = LocationRepository();
      final categoryRepo = CategoryRepository();
      final supplierRepo = SupplierRepository();

      await productRepo.publishProduct(
        productId: 'prod_1',
        businessId: bizId,
        name: 'Classic Oxford Shirt',
        sku: 'TS-SHIRT-001',
        brandId: 'brand_1',
        categoryId: 'cat_1',
        supplierId: 'sup_1',
        taxCategory: 'Standard',
        costPriceCents: 2000,
        retailPriceCents: 4500,
        openingStock: 50,
        trackStockLevels: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: bizId,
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

    testWidgets('1. Desktop 1440px: 4 vertical alignment lines match exactly', (
      tester,
    ) async {
      await pumpInventoryAtWidth(tester, width: 1440);

      // Verify the 4 KPI cards exist
      expect(find.text('Total Styles'), findsOneWidget);
      expect(find.text('In Stock'), findsWidgets);
      expect(find.text('Low Stock'), findsWidgets);
      expect(find.text('Out of Stock'), findsWidgets);

      // Find key landmark widgets
      final totalStylesCard = tester.getRect(
        find
            .ancestor(
              of: find.text('Total Styles'),
              matching: find.byType(Container),
            )
            .first,
      );

      // Select product to reveal the 4-column right-hand drawer
      await tester.tap(find.text('Classic Oxford Shirt').first);
      await tester.pumpAndSettle();

      final selectProductCard = tester.getRect(
        find
            .ancestor(
              of: find.text('Selected Product'),
              matching: find.byType(Container),
            )
            .first,
      );

      final insightsCard = tester.getRect(
        find
            .ancestor(
              of: find.text('Inventory Insights'),
              matching: find.byType(Container),
            )
            .first,
      );

      final quickActionsCard = tester.getRect(
        find
            .ancestor(
              of: find.text('Quick Actions'),
              matching: find.byType(Container),
            )
            .first,
      );

      // EXACT ACCEPTANCE CHECK:
      // Line 1: LEFT EDGE of KPI cards matches LEFT EDGE of Inventory Insights
      expect(
        totalStylesCard.left,
        equals(insightsCard.left),
        reason:
            'KPI cards left edge must align with Inventory Insights left edge',
      );

      // Line 2: MAIN/RIGHT DIVIDER: right edge of table region (insightsCard.right) matches
      // and gap to sidebar is consistent 16px
      final mainRightGap = selectProductCard.left - insightsCard.right;
      expect(
        mainRightGap,
        closeTo(16.0, 0.5),
        reason:
            'Horizontal grid gap between left and right regions must be 16px',
      );

      final bottomGap = quickActionsCard.left - insightsCard.right;
      expect(
        bottomGap,
        closeTo(16.0, 0.5),
        reason: 'Horizontal grid gap between bottom regions must be 16px',
      );

      // Line 3: SIDEBAR LEFT: Select Product left matches Quick Actions left
      expect(
        selectProductCard.left,
        equals(quickActionsCard.left),
        reason:
            'Select Product left edge must align exactly with Quick Actions left edge',
      );

      // Line 4: RIGHT EDGE: Select Product right matches Quick Actions right
      expect(
        selectProductCard.right,
        equals(quickActionsCard.right),
        reason:
            'Select Product right edge must align exactly with Quick Actions right edge',
      );

      // Both sidebar cards must have identical width
      expect(
        selectProductCard.width,
        equals(quickActionsCard.width),
        reason:
            'Select Product and Quick Actions must have identical 4-column width',
      );

      // Bottom row same height
      expect(
        insightsCard.height,
        closeTo(quickActionsCard.height, 0.5),
        reason:
            'Inventory Insights and Quick Actions must share identical height',
      );
      expect(
        insightsCard.top,
        closeTo(quickActionsCard.top, 0.5),
        reason:
            'Inventory Insights and Quick Actions must share identical top baseline',
      );
      expect(
        insightsCard.bottom,
        closeTo(quickActionsCard.bottom, 0.5),
        reason:
            'Inventory Insights and Quick Actions must share identical bottom baseline',
      );
    });

    testWidgets('2. KPI cards have identical widths and equal heights', (
      tester,
    ) async {
      await pumpInventoryAtWidth(tester, width: 1440);

      final totalStyles = tester.getRect(
        find
            .ancestor(
              of: find.text('Total Styles'),
              matching: find.byType(Container),
            )
            .first,
      );

      final inStock = tester.getRect(
        find
            .ancestor(
              of: find.text('In Stock').first,
              matching: find.byType(Container),
            )
            .first,
      );

      final lowStock = tester.getRect(
        find
            .ancestor(
              of: find.text('Low Stock'),
              matching: find.byType(Container),
            )
            .first,
      );

      final outOfStock = tester.getRect(
        find
            .ancestor(
              of: find.text('Out of Stock'),
              matching: find.byType(Container),
            )
            .first,
      );

      // Verify identical width
      expect(totalStyles.width, closeTo(inStock.width, 0.5));
      expect(inStock.width, closeTo(lowStock.width, 0.5));
      expect(lowStock.width, closeTo(outOfStock.width, 0.5));

      // Verify identical height
      expect(totalStyles.height, closeTo(inStock.height, 0.5));
      expect(inStock.height, closeTo(lowStock.height, 0.5));
      expect(lowStock.height, closeTo(outOfStock.height, 0.5));
    });

    testWidgets('3. Location header shows canonical "name · City" format', (
      tester,
    ) async {
      await pumpInventoryAtWidth(tester, width: 1440);

      expect(
        find.text('Viewing inventory at Winst sai kalyan · Bangalore'),
        findsOneWidget,
      );
    });

    testWidgets(
      '4. Responsive tests across 1920, 1600, 1366, 1280 do not overflow',
      (tester) async {
        for (final w in [1920.0, 1600.0, 1366.0, 1280.0]) {
          await pumpInventoryAtWidth(tester, width: w);
          expect(
            tester.takeException(),
            isNull,
            reason: 'No RenderFlex overflow at width $w',
          );
        }
      },
    );

    testWidgets(
      '5. Quick Actions buttons fill card with equal height and no overflow',
      (tester) async {
        await pumpInventoryAtWidth(tester, width: 1440);

        expect(find.text('Generate Report'), findsOneWidget);
        expect(find.text('Bulk Update'), findsOneWidget);
        expect(find.text('Low Stock Alerts'), findsOneWidget);

        final btn1 = tester.getRect(
          find
              .ancestor(
                of: find.text('Generate Report'),
                matching: find.byType(OutlinedButton),
              )
              .first,
        );

        final btn2 = tester.getRect(
          find
              .ancestor(
                of: find.text('Bulk Update'),
                matching: find.byType(OutlinedButton),
              )
              .first,
        );

        expect(btn1.height, equals(btn2.height));
        expect(btn1.top, equals(btn2.top));
      },
    );
  });
}
