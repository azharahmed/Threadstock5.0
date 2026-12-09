import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/create_purchase_order_view.dart';

void main() {
  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    CurrentBusinessService.instance.setCurrentBusinessId('test_biz');
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('Low Stock Threshold Repository & Models', () {
    test(
      'ProductVariant supports lowStockThreshold serialization and copyWith',
      () {
        final variant = ProductVariant(
          id: 'var-1',
          productId: 'prod-1',
          sku: 'SKU-1',
          lowStockThreshold: 15,
        );
        expect(variant.lowStockThreshold, equals(15));

        final json = variant.toJson();
        expect(json['low_stock_threshold'], equals(15));

        final fromJson = ProductVariant.fromJson(json);
        expect(fromJson.lowStockThreshold, equals(15));

        final modified = variant.copyWith(lowStockThreshold: 25);
        expect(modified.lowStockThreshold, equals(25));

        final cleared = variant.copyWith(clearLowStockThreshold: true);
        expect(cleared.lowStockThreshold, isNull);
      },
    );

    test(
      'ProductRepository.saveLowStockThresholds updates default and variant overrides',
      () async {
        CurrentBusinessService.instance.setCurrentBusinessId('biz-1');
        final repo = ProductRepository();
        const prodId = 'prod-100';

        final prod = await repo.publishProduct(
          productId: prodId,
          businessId: 'biz-1',
          name: 'Oxford Shirt',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'OXF-01',
          trackStockLevels: true,
          lowStockThreshold: null,
        );
        expect(prod.lowStockThreshold, isNull);

        final v1 = await repo.createVariant(
          productId: prodId,
          businessId: 'biz-1',
          sku: 'OXF-WHITE-S',
          costPriceCents: 1000,
          retailPriceCents: 2000,
        );
        final v2 = await repo.createVariant(
          productId: prodId,
          businessId: 'biz-1',
          sku: 'OXF-WHITE-M',
          costPriceCents: 1000,
          retailPriceCents: 2000,
        );

        // Save threshold: default 10, variant overrides: v1 = 5, v2 = null (inherit)
        await repo.saveLowStockThresholds(
          productId: prodId,
          defaultThreshold: 10,
          mode: 'per_variant',
          overrides: [
            {'variant_id': v1.id, 'threshold': 5},
            {'variant_id': v2.id, 'threshold': null},
          ],
          businessId: 'biz-1',
        );

        final updatedProd = await repo.getProduct(prodId);
        expect(updatedProd?.lowStockThreshold, equals(10));

        final updatedVariants = await repo.getProductVariants(prodId);
        final var1 = updatedVariants.firstWhere((v) => v.id == v1.id);
        final var2 = updatedVariants.firstWhere((v) => v.id == v2.id);
        expect(var1.lowStockThreshold, equals(5));
        expect(var2.lowStockThreshold, isNull);

        // Now switch back to mode 'all' -> all variant overrides are cleared
        await repo.saveLowStockThresholds(
          productId: prodId,
          defaultThreshold: 20,
          mode: 'all',
          overrides: [],
          businessId: 'biz-1',
        );

        final allProd = await repo.getProduct(prodId);
        expect(allProd?.lowStockThreshold, equals(20));

        final allVariants = await repo.getProductVariants(prodId);
        for (final v in allVariants) {
          expect(v.lowStockThreshold, isNull);
        }
      },
    );
  });

  group('Low Stock Threshold UI in InventoryProductsView', () {
    Future<void> pumpView(
      WidgetTester tester, {
      required ProductRepository productRepo,
      required InventoryRepository inventoryRepo,
      required LocationRepository locationRepo,
      required CategoryRepository categoryRepo,
      required SupplierRepository supplierRepo,
      void Function({
        required String productId,
        required String productName,
        String? sku,
        String? variantId,
        String? variantName,
        String? supplierId,
        String? supplierName,
        String? locationId,
        int? costPrice,
        int? available,
      })?
      onReplenish,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await locationRepo.createLocation(
        businessId: 'test_biz',
        name: 'Main Location',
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
              onReplenish: onReplenish,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Unconfigured threshold shows "Not configured" and [Set Threshold] button',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        await productRepo.publishProduct(
          productId: 'p-unconfigured',
          businessId: 'test_biz',
          name: 'Classic Tee',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 500,
          retailPriceCents: 1500,
          sku: 'TEE-01',
          trackStockLevels: true,
          lowStockThreshold: null,
          locationId: 'loc_main',
          openingStock: 50,
        );

        await pumpView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        // Tap the product row to select it into the right drawer
        await tester.tap(find.text('Classic Tee').first);
        await tester.pumpAndSettle();

        expect(find.text('Selected Product'), findsOneWidget);
        expect(find.text('Low Stock Threshold'), findsOneWidget);
        expect(find.text('Not configured'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('set_low_stock_threshold_btn')),
          findsOneWidget,
        );
        expect(find.text('Set Threshold'), findsOneWidget);
      },
    );

    testWidgets(
      'Configured threshold above stock level shows normal state with [Edit] button',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        await productRepo.publishProduct(
          productId: 'p-normal',
          businessId: 'test_biz',
          name: 'Linen Shirt',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 800,
          retailPriceCents: 2400,
          sku: 'LIN-01',
          trackStockLevels: true,
          lowStockThreshold: 20,
          locationId: 'loc_main',
          openingStock: 50, // 50 > 20 -> normal state
        );

        await pumpView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        await tester.tap(find.text('Linen Shirt').first);
        await tester.pumpAndSettle();

        expect(find.text('Low Stock Threshold'), findsOneWidget);
        expect(find.text('20 units'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('edit_low_stock_threshold_btn')),
          findsOneWidget,
        );
        expect(find.text('Edit'), findsOneWidget);
      },
    );

    testWidgets(
      'Stock at/below threshold displays Low Stock operational state and [Replenish] button',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        String? replenishedProduct;
        int? replenishedAvailable;

        await productRepo.publishProduct(
          productId: 'p-low',
          businessId: 'test_biz',
          name: 'Chino Trousers',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1200,
          retailPriceCents: 3200,
          sku: 'CHN-01',
          trackStockLevels: true,
          lowStockThreshold: 20,
          locationId: 'loc_main',
          openingStock: 8, // 8 <= 20 -> low stock
        );

        await pumpView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
          onReplenish:
              ({
                required productId,
                required productName,
                sku,
                variantId,
                variantName,
                supplierId,
                supplierName,
                locationId,
                costPrice,
                available,
              }) {
                replenishedProduct = productName;
                replenishedAvailable = available;
              },
        );

        await tester.tap(find.text('Chino Trousers').first);
        await tester.pumpAndSettle();

        // Operational banner checks
        expect(
          find.byKey(const ValueKey('low_stock_operational_alert')),
          findsOneWidget,
        );
        expect(find.text('Low Stock'), findsWidgets);
        expect(find.text('8 units available • Threshold 20'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('replenish_stock_btn')),
          findsOneWidget,
        );
        expect(find.text('Replenish'), findsOneWidget);

        // Tapping replenish triggers callback with prefilled arguments
        await tester.tap(find.byKey(const ValueKey('replenish_stock_btn')));
        await tester.pumpAndSettle();

        expect(replenishedProduct, equals('Chino Trousers'));
        expect(replenishedAvailable, equals(8));
      },
    );

    testWidgets(
      'Set Threshold modal allows configuring default and saving threshold',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        await productRepo.publishProduct(
          productId: 'p-modal',
          businessId: 'test_biz',
          name: 'Denim Jacket',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'DNM-01',
          trackStockLevels: true,
          lowStockThreshold: null,
          locationId: 'loc_main',
          openingStock: 15,
        );

        await pumpView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        await tester.tap(find.text('Denim Jacket').first);
        await tester.pumpAndSettle();

        // Click Set Threshold
        await tester.tap(
          find.byKey(const ValueKey('set_low_stock_threshold_btn')),
        );
        await tester.pumpAndSettle();

        // Verify Modal UI
        expect(
          find.text('Alert me when available stock reaches:'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('low_stock_threshold_input')),
          findsOneWidget,
        );

        // Enter 20 units
        await tester.enterText(
          find.byKey(const ValueKey('low_stock_threshold_input')),
          '20',
        );
        await tester.pumpAndSettle();

        // Save
        await tester.tap(find.byKey(const ValueKey('save_threshold_btn')));
        await tester.pumpAndSettle();

        // Since available was 15 and threshold is 20, product is now in Low Stock state!
        expect(
          find.byKey(const ValueKey('low_stock_operational_alert')),
          findsOneWidget,
        );
        expect(find.text('15 units available • Threshold 20'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('replenish_stock_btn')),
          findsOneWidget,
        );
      },
    );
  });

  group('CreatePurchaseOrderView Prefilling & No Demo Data', () {
    testWidgets(
      'CreatePurchaseOrderView does not display hardcoded mock products and prefills initial items',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: CreatePurchaseOrderView(
                initialProductId: 'prod-pref-1',
                initialProductName: 'Silk Blend Scarf',
                initialSku: 'SLK-SCF-01',
                initialVariantName: 'Navy / Silk',
                initialAvailable: 4,
                initialCostPrice: 35,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check prefilled line item
        expect(find.text('Silk Blend Scarf'), findsOneWidget);
        expect(find.text('SLK-SCF-01'), findsOneWidget);
        expect(find.text('Navy / Silk'), findsOneWidget);

        // Confirm demo products like "Wool Overcoat" or "Classic Oxford Shirt" are NOT present
        expect(find.text('Wool Overcoat'), findsNothing);
        expect(find.text('Classic Oxford Shirt'), findsNothing);
      },
    );
  });
}
