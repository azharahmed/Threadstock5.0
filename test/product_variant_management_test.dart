import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/add_product_variant_dialog.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

import 'helpers/pos_test_actor.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    ActiveSaleSession.instance.clear();
  });

  group('THREADSTOCK PRODUCT VARIANT MANAGEMENT TEST SUITE', () {
    testWidgets(
      '1. Add Variant Dialog: fashion attributes optional, margin calculation, SKU generation',
      (tester) async {
        final productRepo = ProductRepository();
        final locationRepo = LocationRepository();

        LocationRepository.setLocationsForTesting('biz_01', [
          const StockLocation(
            id: 'loc_main',
            businessId: 'biz_01',
            name: 'Main Location',
            locationType: 'warehouse',
          ),
        ]);

        final product = await productRepo.publishProduct(
          productId: 'prod_101',
          businessId: 'biz_01',
          name: 'ThreadStock Classic Tee',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          costPriceCents: 10000,
          retailPriceCents: 15000,
          sku: 'TS-TEE-BLK-S',
          trackStockLevels: true,
          locationId: 'loc_main',
          openingStock: 10,
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        bool? saveResult;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () async {
                      saveResult = await AddProductVariantDialog.show(
                        context,
                        productId: product.id,
                        productName: product.name,
                        businessId: 'biz_01',
                        defaultCostPriceCents:
                            ProductRepository.getFallbackVariants(
                              product.id,
                            ).first.costPriceCents,
                        defaultRetailPriceCents:
                            ProductRepository.getFallbackVariants(
                              product.id,
                            ).first.retailPriceCents,
                        productRepository: productRepo,
                        locationRepository: locationRepo,
                      );
                    },
                    child: const Text('Open Modal'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Modal'));
        await tester.pumpAndSettle();

        // Verify modal headers and fields
        expect(find.text('Add Variant'), findsOneWidget);
        expect(find.text('Generate SKU'), findsOneWidget);
        expect(find.text('Color'), findsOneWidget);
        expect(find.text('Size'), findsOneWidget);
        expect(find.text('Material'), findsOneWidget);
        expect(find.text('Unit Cost (₹)'), findsOneWidget);
        expect(find.text('Selling Price (₹) *'), findsOneWidget);
        expect(find.text('Opening Stock'), findsOneWidget);
        expect(find.text('Stock Location'), findsOneWidget);

        // Verify default margin calculation: (150 - 100) / 150 = 33.3%
        expect(find.textContaining('Margin: 33.3%'), findsOneWidget);

        // Tap Generate SKU
        await tester.tap(find.text('Generate SKU'));
        await tester.pumpAndSettle();

        // Enter optional color, size, material
        final colorField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'e.g. Navy',
        );
        await tester.enterText(colorField, 'Black');

        final sizeField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'e.g. M or 42',
        );
        await tester.enterText(sizeField, 'M');

        final materialField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'e.g. 100% Cotton',
        );
        await tester.enterText(materialField, 'Cotton');

        // Override SKU to custom
        final skuField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText == 'e.g. TS-PRD-NVY-M-001',
        );
        await tester.enterText(skuField, 'TS-TEE-BLK-M');

        // Set opening stock to 20
        final openingStockField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '0',
        );
        await tester.enterText(openingStockField, '20');
        await tester.pumpAndSettle();

        // Save variant
        await tester.tap(find.text('Save Variant'));
        await tester.pumpAndSettle();

        expect(saveResult, isTrue);

        final variants = ProductRepository.getFallbackVariants(product.id);
        expect(variants.length, equals(2));

        final createdVariant = variants.firstWhere(
          (v) => v.sku == 'TS-TEE-BLK-M',
        );
        expect(createdVariant.color, equals('Black'));
        expect(createdVariant.size, equals('M'));
        expect(createdVariant.material, equals('Cotton'));
        expect(createdVariant.costPriceCents, equals(10000));
        expect(createdVariant.retailPriceCents, equals(15000));

        // Verify inventory was created for this variant (Opening Stock: 20)
        final balances = await InventoryRepository().getVariantBalances(
          variantId: createdVariant.id,
          locationId: 'loc_main',
          businessId: 'biz_01',
        );
        expect(balances['available'], equals(20));
      },
    );

    test('2. SKU Uniqueness validation blocks duplicate SKUs', () async {
      final productRepo = ProductRepository();

      final product = await productRepo.publishProduct(
        productId: 'prod_sku_test',
        businessId: 'biz_sku',
        name: 'Denim Jeans',
        brandId: 'b_1',
        categoryId: 'c_1',
        supplierId: 's_1',
        taxCategory: 'Standard',
        costPriceCents: 15000,
        retailPriceCents: 25000,
        sku: 'TS-DJ-32-BLU',
        trackStockLevels: true,
        locationId: 'loc_1',
        openingStock: 5,
      );

      // Existing SKU should be unavailable
      final isExistingAvailable = await productRepo.checkSkuAvailable(
        sku: 'TS-DJ-32-BLU',
        productId: product.id,
      );
      expect(isExistingAvailable, isFalse);

      // Distinct SKU should be available
      final isNewAvailable = await productRepo.checkSkuAvailable(
        sku: 'TS-DJ-34-BLU',
        productId: product.id,
      );
      expect(isNewAvailable, isTrue);

      // Creating a variant with duplicate SKU must throw an ArgumentError
      expect(
        () async => await productRepo.createVariant(
          productId: product.id,
          businessId: 'biz_sku',
          sku: 'TS-DJ-32-BLU',
          costPriceCents: 15000,
          retailPriceCents: 25000,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    testWidgets(
      '3. Product Details: dynamic Variants (2) and Total Stock aggregation',
      (tester) async {
        final productRepo = ProductRepository();
        final locationRepo = LocationRepository();

        LocationRepository.setLocationsForTesting('biz_sum', [
          const StockLocation(
            id: 'loc_main',
            businessId: 'biz_sum',
            name: 'Main Warehouse',
            locationType: 'warehouse',
          ),
        ]);

        final product = await productRepo.publishProduct(
          productId: 'prod_summary_test',
          businessId: 'biz_sum',
          name: 'Oxford Buttondown',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          costPriceCents: 8000,
          retailPriceCents: 12000,
          sku: 'TS-OBD-WHT-S',
          trackStockLevels: true,
          locationId: 'loc_main',
          openingStock: 100,
        );

        // Add second variant with 20 stock
        await productRepo.createVariant(
          productId: product.id,
          businessId: 'biz_sum',
          sku: 'TS-OBD-WHT-M',
          color: 'White',
          size: 'M',
          costPriceCents: 8000,
          retailPriceCents: 12000,
          initialStock: 20,
          locationId: 'loc_main',
        );

        // Verify aggregate stock = 100 + 20 = 120
        final details = await productRepo.getProductDetails(product.id);
        expect(details!['totalStock'], equals(120));
        expect((details['variants'] as List).length, equals(2));

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProductDetailsView(
                productId: product.id,
                businessId: 'biz_sum',
                productRepository: productRepo,
                locationRepository: locationRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Product Details has dynamic tab "Variants (2)"
        expect(find.text('Variants (2)'), findsOneWidget);

        // Total Stock Available card shows 120 units
        expect(find.text('120 units'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Variant 3-dot Action Menu: View, Edit Variant, Adjust Stock, Stock History, Disable',
      (tester) async {
        final productRepo = ProductRepository();
        final locationRepo = LocationRepository();

        LocationRepository.setLocationsForTesting('biz_menu', [
          const StockLocation(
            id: 'loc_main',
            businessId: 'biz_menu',
            name: 'Main Warehouse',
            locationType: 'warehouse',
          ),
        ]);

        final product = await productRepo.publishProduct(
          productId: 'prod_menu_test',
          businessId: 'biz_menu',
          name: 'Chino Pant',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          costPriceCents: 10000,
          retailPriceCents: 20000,
          sku: 'TS-CP-KHK-30',
          trackStockLevels: true,
          locationId: 'loc_main',
          openingStock: 15,
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProductDetailsView(
                productId: product.id,
                businessId: 'biz_menu',
                productRepository: productRepo,
                locationRepository: locationRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Variants (1)'));
        await tester.pumpAndSettle();

        // Find the 3-dot menu button in the variant table row
        final moreButton = find.byIcon(Icons.more_vert_rounded);
        expect(moreButton, findsOneWidget);

        await tester.tap(moreButton);
        await tester.pumpAndSettle();

        // Verify menu options
        expect(find.text('View'), findsOneWidget);
        expect(find.text('Edit Variant'), findsOneWidget);
        expect(find.text('Adjust Stock'), findsOneWidget);
        expect(find.text('Stock History'), findsOneWidget);
        expect(find.text('Disable Variant'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Edit Variant: Stock is read-only, price edit does not change stock',
      (tester) async {
        final productRepo = ProductRepository();
        final locationRepo = LocationRepository();

        final product = await productRepo.publishProduct(
          productId: 'prod_edit_test',
          businessId: 'biz_edit',
          name: 'Polo Shirt',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          costPriceCents: 5000,
          retailPriceCents: 10000,
          sku: 'TS-PS-RED-L',
          trackStockLevels: true,
          locationId: 'loc_main',
          openingStock: 30,
        );

        final variant = ProductRepository.getFallbackVariants(product.id).first;

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        bool? editResult;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () async {
                      editResult = await AddProductVariantDialog.show(
                        context,
                        productId: product.id,
                        productName: product.name,
                        businessId: 'biz_edit',
                        initialVariant: variant,
                        currentStock: 30,
                        productRepository: productRepo,
                        locationRepository: locationRepo,
                      );
                    },
                    child: const Text('Open Edit Modal'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Edit Modal'));
        await tester.pumpAndSettle();

        // Modal title is "Edit Variant"
        expect(find.text('Edit Variant'), findsOneWidget);

        // Available stock is shown as read-only notice
        expect(
          find.textContaining('Available Stock: 30 units'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Use the "Adjust Stock" action to modify inventory',
          ),
          findsOneWidget,
        );

        // Update selling price to ₹120 (12000 paise)
        final sellingPriceField = find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '100.00',
        );
        await tester.enterText(sellingPriceField, '120');
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save Changes'));
        await tester.pumpAndSettle();

        expect(editResult, isTrue);

        final updatedVariant = ProductRepository.getFallbackVariants(
          product.id,
        ).first;
        expect(updatedVariant.retailPriceCents, equals(12000));

        // Verify stock balance remains strictly unchanged at 30
        final balances = await InventoryRepository().getVariantBalances(
          variantId: variant.id,
          locationId: 'loc_main',
          businessId: 'biz_edit',
        );
        expect(balances['available'], equals(30));
      },
    );

    testWidgets(
      '6. Product Creation Flow: Has Variants toggle and combination generator',
      (tester) async {
        final productRepo = ProductRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();
        final locationRepo = LocationRepository();

        tester.view.physicalSize = const Size(1920, 3500);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(
                businessId: 'biz_create',
                productRepository: productRepo,
                categoryRepository: categoryRepo,
                supplierRepository: supplierRepo,
                locationRepository: locationRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Product Variants & Options'), findsOneWidget);
        expect(find.text('Simple Product'), findsOneWidget);

        // Toggle switch to TRUE (currently false)
        final hasVariantsSwitch = find.byWidgetPredicate(
          (w) => w is Switch && w.value == false,
        );
        expect(hasVariantsSwitch, findsOneWidget);
        await tester.tap(hasVariantsSwitch);
        await tester.pumpAndSettle();

        expect(find.text('Product with Variants'), findsOneWidget);

        // Verify generator UI appears
        expect(find.text('Combination Generator'), findsOneWidget);
        expect(find.text('Colors:'), findsOneWidget);
        expect(find.text('Sizes:'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'Add Variant' || w.data == 'Generate Variants'),
          ),
          findsOneWidget,
        );

        // Tap quick pick chips for Colors: Black, White
        await tester.tap(find.widgetWithText(FilterChip, 'Black'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilterChip, 'White'));
        await tester.pumpAndSettle();

        // Tap quick pick chips for Sizes: S, M, L
        await tester.tap(find.widgetWithText(FilterChip, 'S'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilterChip, 'M'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilterChip, 'L'));
        await tester.pumpAndSettle();

        // Click "Add Variant" -> generates 2 * 3 = 6 combinations
        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'Add Variant' || w.data == 'Generate Variants'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Configured Variants (6)'), findsOneWidget);
        expect(find.text('Black / S'), findsOneWidget);
        expect(find.text('Black / M'), findsOneWidget);
        expect(find.text('Black / L'), findsOneWidget);
        expect(find.text('White / S'), findsOneWidget);
        expect(find.text('White / M'), findsOneWidget);
        expect(find.text('White / L'), findsOneWidget);

        // Unwanted combinations can be removed
        final removeButtons = find.byIcon(Icons.delete_outline_rounded);
        expect(removeButtons, findsNWidgets(6));

        // Remove the last variant (White / L)
        await tester.tap(removeButtons.last);
        await tester.pumpAndSettle();

        expect(find.text('Configured Variants (5)'), findsOneWidget);
      },
    );

    testWidgets(
      '7. Sales View: Product with multiple variants requires choosing exact variant',
      (tester) async {
        final productRepo = ProductRepository();

        CurrentBusinessService.instance.setCurrentBusiness(
          Business(
            id: 'biz_sales',
            ownerUserId: 'user_1',
            legalName: 'Test Business',
            businessType: 'Retail',
            countryCode: 'IN',
            currencyCode: 'INR',
            locationRange: '1',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        LocationRepository.setLocationsForTesting('biz_sales', [
          const StockLocation(
            id: 'loc_pos',
            businessId: 'biz_sales',
            name: 'Main Store POS',
            locationType: 'store',
          ),
        ]);
        CurrentBusinessService.instance.setCurrentLocationId('loc_pos');
        ActiveSaleSession.instance.locationId = 'loc_pos';
        authenticatePosTestActor(userId: 'user_1', businessId: 'biz_sales');
        addTearDown(resetPosTestActor);

        // Create product with 2 variants
        final product = await productRepo.publishProduct(
          productId: 'prod_sales_test',
          businessId: 'biz_sales',
          name: 'Graphic Hoodie',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          costPriceCents: 12000,
          retailPriceCents: 20000,
          sku: 'TS-HD-BLK-M',
          trackStockLevels: true,
          locationId: 'loc_pos',
          openingStock: 10,
        );

        // Set color & size on first variant
        final v1 = ProductRepository.getFallbackVariants(product.id).first;
        await productRepo.updateVariant(
          variantId: v1.id,
          productId: product.id,
          businessId: 'biz_sales',
          color: 'Black',
          size: 'M',
        );

        await productRepo.createVariant(
          productId: product.id,
          businessId: 'biz_sales',
          sku: 'TS-HD-NVY-L',
          color: 'Navy',
          size: 'L',
          costPriceCents: 12000,
          retailPriceCents: 22000,
          initialStock: 8,
          locationId: 'loc_pos',
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        // Verify the product list button shows "Select Variant" because variants.length > 1
        expect(find.text('Select Variant'), findsOneWidget);

        // Tap "Select Variant"
        await tester.tap(find.text('Select Variant'));
        await tester.pumpAndSettle();

        // Selection modal appears showing both options
        expect(find.text('Select Variant'), findsWidgets);
        expect(find.text('Black / M'), findsOneWidget);
        expect(find.text('Navy / L'), findsOneWidget);
        expect(find.text('10 in stock'), findsOneWidget);
        expect(find.text('8 in stock'), findsOneWidget);
        expect(find.text('SKU: TS-HD-BLK-M'), findsOneWidget);
        expect(find.text('SKU: TS-HD-NVY-L'), findsOneWidget);

        // Click Add on the Navy / L variant
        final addButtons = find.widgetWithText(ElevatedButton, 'Add');
        expect(addButtons, findsNWidgets(2));
        await tester.tap(addButtons.last);
        await tester.pumpAndSettle();

        // Modal closes, Cart panel displays chosen variant
        expect(find.text('Graphic Hoodie'), findsWidgets);
        expect(find.text('Navy • L'), findsOneWidget);
        expect(find.text('₹220'), findsWidgets);
      },
    );
  });
}
