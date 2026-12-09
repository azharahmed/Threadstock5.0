import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';

void main() {
  group('1. Canonical Stock Status Resolver Unit Tests', () {
    test('available 0, threshold 5 -> Out of Stock (Zero-stock precedence)', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 0,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.outOfStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 0,
          effectiveThreshold: 5,
        ),
        isFalse,
      );
    });

    test('available 1, threshold 5 -> Low Stock', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 1,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.lowStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 1,
          effectiveThreshold: 5,
        ),
        isTrue,
      );
    });

    test('available 5, threshold 5 -> Low Stock', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 5,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.lowStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 5,
          effectiveThreshold: 5,
        ),
        isTrue,
      );
    });

    test('available 6, threshold 5 -> In Stock', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 6,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.inStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 6,
          effectiveThreshold: 5,
        ),
        isFalse,
      );
    });

    test('available 96, threshold 5 -> In Stock (Product4 live case)', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 96,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.inStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 96,
          effectiveThreshold: 5,
        ),
        isFalse,
      );
    });

    test('available 196, threshold 5 -> In Stock (After +100 adjustment)', () {
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 196,
        effectiveThreshold: 5,
      );
      expect(status, equals(StockStatus.inStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 196,
          effectiveThreshold: 5,
        ),
        isFalse,
      );
    });

    test('variant threshold null -> product threshold used', () {
      final effective = ProductInventorySummary.resolveEffectiveThreshold(
        productThreshold: 5,
        variantThreshold: null,
      );
      expect(effective, equals(5));

      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 96,
        productThreshold: 5,
        variantThreshold: null,
      );
      expect(status, equals(StockStatus.inStock));
    });

    test('variant threshold set -> variant threshold overrides product', () {
      // Example: product = 5, variant = 20, available = 10 -> Low Stock
      final effective = ProductInventorySummary.resolveEffectiveThreshold(
        productThreshold: 5,
        variantThreshold: 20,
      );
      expect(effective, equals(20));

      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 10,
        productThreshold: 5,
        variantThreshold: 20,
      );
      expect(status, equals(StockStatus.lowStock));
      expect(
        ProductInventorySummary.isLowStock(
          availableQty: 10,
          productThreshold: 5,
          variantThreshold: 20,
        ),
        isTrue,
      );
    });

    test('both thresholds null -> approved default threshold policy or in-stock', () {
      final effectiveWithDefault =
          ProductInventorySummary.resolveEffectiveThreshold(
        productThreshold: null,
        variantThreshold: null,
        defaultPolicy: 10,
      );
      expect(effectiveWithDefault, equals(10));

      final effectiveWithoutDefault =
          ProductInventorySummary.resolveEffectiveThreshold(
        productThreshold: null,
        variantThreshold: null,
      );
      expect(effectiveWithoutDefault, isNull);

      // Without threshold, positive stock is In Stock
      final status = ProductInventorySummary.resolveStockStatus(
        availableQty: 15,
        productThreshold: null,
        variantThreshold: null,
      );
      expect(status, equals(StockStatus.inStock));
    });
  });

  group('2. Product4 Live Workflow, Selected Product & Invalidation Tests', () {
    late ProductRepository productRepo;
    late ProductMediaRepository mediaRepo;
    late LocationRepository locationRepo;
    late InventoryRepository inventoryRepo;
    late CategoryRepository categoryRepo;
    late SupplierRepository supplierRepo;

    setUp(() {
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      LocationRepository.clearLocalState();
      CategoryRepository.clearLocalState();
      SupplierRepository.clearLocalState();
      CurrentBusinessService.instance.setCurrentBusinessId('biz_fashion');

      mediaRepo = ProductMediaRepository();
      productRepo = ProductRepository(mediaRepository: mediaRepo);
      locationRepo = LocationRepository();
      inventoryRepo = InventoryRepository();
      categoryRepo = CategoryRepository();
      supplierRepo = SupplierRepository();
    });

    Future<void> pumpInventoryView(
      WidgetTester tester, {
      required String locationId,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
          home: Scaffold(
            body: InventoryProductsView(
              businessId: 'biz_fashion',
              locationId: locationId,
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

    testWidgets(
      'Product4 @ Winst sai kalyan (available: 96, threshold: 5) shows IN STOCK, no low stock warning',
      (tester) async {
        final locWinst = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
          businessId: 'biz_fashion',
        );

        final prod = await productRepo.publishProduct(
          businessId: 'biz_fashion',
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          lowStockThreshold: 5,
          locationId: locWinst.id,
          openingStock: 96,
        );

        final vId = ProductRepository.getFallbackVariants(prod.id).first.id;
        ProductRepository.setFallbackInventory('${vId}_${locWinst.id}', 96);

        await pumpInventoryView(tester, locationId: locWinst.id);

        // 1. Table row badge displays In Stock
        expect(find.text('In Stock'), findsWidgets);
        expect(find.text('96 units available'), findsOneWidget);

        // 2. Select product into right drawer
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsOneWidget);

        // 3. Low stock warning must NOT be shown
        expect(
          find.byKey(const ValueKey('low_stock_operational_alert')),
          findsNothing,
        );

        // 4. Urgent Replenish button must NOT be shown
        expect(
          find.byKey(const ValueKey('replenish_stock_btn')),
          findsNothing,
        );

        // 5. Clean configured threshold row is shown
        expect(find.text('Low Stock Threshold'), findsOneWidget);
        expect(find.text('5 units'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('edit_low_stock_threshold_btn')),
          findsOneWidget,
        );

        // 6. Metrics KPI: Low Stock count is 0, In Stock count is 1
        expect(find.text('1'), findsWidgets);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.padding == const EdgeInsets.symmetric(horizontal: 8, vertical: 3) &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    const Color(0xFFFEF3C7),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Product4 @ elegant (available: 0, threshold: 5) shows OUT OF STOCK, NOT Low Stock',
      (tester) async {
        final locElegant = await locationRepo.createLocation(
          name: 'elegant',
          businessId: 'biz_fashion',
        );

        final prod = await productRepo.publishProduct(
          businessId: 'biz_fashion',
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          lowStockThreshold: 5,
          locationId: locElegant.id,
          openingStock: 0,
        );

        final vId = ProductRepository.getFallbackVariants(prod.id).first.id;
        ProductRepository.setFallbackInventory('${vId}_${locElegant.id}', 0);

        await pumpInventoryView(tester, locationId: locElegant.id);

        // 1. Table row badge displays Out of Stock (NOT Low Stock)
        expect(find.text('Out of Stock'), findsWidgets);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.padding == const EdgeInsets.symmetric(horizontal: 8, vertical: 3) &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    const Color(0xFFFEF3C7),
          ),
          findsNothing,
        );

        // 2. Select product into right drawer
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        // 3. Operational alert banner must NOT be shown
        expect(
          find.byKey(const ValueKey('low_stock_operational_alert')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('replenish_stock_btn')),
          findsNothing,
        );

        // 4. Zero stock view is shown
        expect(find.textContaining('No stock'), findsOneWidget);
      },
    );

    testWidgets(
      'After +100 adjustment, available is 196, threshold is 5, status remains IN STOCK',
      (tester) async {
        final locWinst = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
          businessId: 'biz_fashion',
        );

        final prod = await productRepo.publishProduct(
          businessId: 'biz_fashion',
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          lowStockThreshold: 5,
          locationId: locWinst.id,
          openingStock: 96,
        );

        final vId = ProductRepository.getFallbackVariants(prod.id).first.id;
        ProductRepository.setFallbackInventory('${vId}_${locWinst.id}', 96);

        await pumpInventoryView(tester, locationId: locWinst.id);

        // Perform stock adjustment +100
        await inventoryRepo.adjustStock(
          businessId: 'biz_fashion',
          locationId: locWinst.id,
          variantId: vId,
          quantityDelta: 100,
          reason: 'Restock',
          idempotencyKey: InventoryRepository.generateOperationId(),
        );

        await tester.pumpAndSettle();

        // Re-verify after adjustment
        expect(
          ProductRepository.localFallbackInventory['${vId}_${locWinst.id}'],
          equals(196),
        );

        // Table updates to 196
        expect(find.text('196 units available'), findsOneWidget);
        expect(find.text('In Stock'), findsWidgets);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.padding == const EdgeInsets.symmetric(horizontal: 8, vertical: 3) &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    const Color(0xFFFEF3C7),
          ),
          findsNothing,
        );

        // Select product
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        expect(find.text('196 units'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('low_stock_operational_alert')),
          findsNothing,
        );
      },
    );

    test('DashboardRepository stock health categorizes 96 as In Stock, not Low Stock', () async {
      final locWinst = await locationRepo.createLocation(
        name: 'Winst sai kalyan',
        businessId: 'biz_fashion',
      );

      final prod = await productRepo.publishProduct(
        businessId: 'biz_fashion',
        name: 'Product4',
        brandId: 'b1',
        categoryId: 'c1',
        supplierId: 'a0000000-0000-0000-0000-000000000001',
        taxCategory: 'Standard (18%)',
        costPriceCents: 2000,
        retailPriceCents: 5000,
        sku: 'BR-PRO-97589-BLK-XS',
        trackStockLevels: true,
        lowStockThreshold: 5,
        locationId: locWinst.id,
        openingStock: 96,
      );

      final vId = ProductRepository.getFallbackVariants(prod.id).first.id;
      ProductRepository.setFallbackInventory('${vId}_${locWinst.id}', 96);

      final dashRepo = DashboardRepository(
        locationRepository: locationRepo,
        productRepository: productRepo,
      );
      dashRepo.locationId = locWinst.id;
      final data = await dashRepo.fetchDashboardData(
        businessId: 'biz_fashion',
      );

      expect(data.stockHealth['inStock'], equals(1));
      expect(data.stockHealth['lowStock'], equals(0));
      expect(data.stockHealth['outOfStock'], equals(0));
    });
  });
}
