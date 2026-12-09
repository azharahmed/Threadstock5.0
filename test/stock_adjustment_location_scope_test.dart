import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';

import 'helpers/test_supabase_harness.dart';

class FailingBalanceInventoryRepository extends InventoryRepository {
  bool failNextBalance = true;

  @override
  Future<Map<String, int>> getVariantBalances({
    required String variantId,
    String? locationId,
    String? businessId,
    bool throwOnError = false,
  }) async {
    if (failNextBalance) {
      if (throwOnError) {
        throw Exception('Simulated network error loading balances');
      }
      return {'available': 0, 'damaged': 0, 'committed': 0};
    }
    return super.getVariantBalances(
      variantId: variantId,
      locationId: locationId,
      businessId: businessId,
      throwOnError: throwOnError,
    );
  }
}

void main() {
  late ProductRepository productRepo;
  late ProductMediaRepository mediaRepo;
  late LocationRepository locationRepo;
  late InventoryRepository inventoryRepo;
  late Directory testTempDir;

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    testTempDir = Directory.systemTemp.createTempSync('ts_stock_adj_scope_');
    AppPreferencesService.customPrefsFilePathForTesting =
        '${testTempDir.path}/preferences.json';
    PendingStockOperationStore.customStorageFilePathForTesting =
        '${testTempDir.path}/pending_stock_operations.json';
    PendingStockOperationStore.clearForTesting();
    LocationRepository.customCacheFileForTesting = File(
      '${testTempDir.path}/locations_cache.json',
    );
    AuthService.instance.resetForTesting();
    AuthService.instance.setUnauthenticatedForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    BrandRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    mediaRepo = ProductMediaRepository();
    productRepo = ProductRepository(mediaRepository: mediaRepo);
    locationRepo = LocationRepository();
    inventoryRepo = InventoryRepository();
  });

  tearDown(() async {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    AppPreferencesService.customPrefsFilePathForTesting = null;
    PendingStockOperationStore.clearForTesting();
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    AuthService.instance.resetForTesting();
    ProductRepository.clearLocalState();
    LocationRepository.clearLocalState();
    LocationRepository.customCacheFileForTesting = null;
    await TestSupabaseHarness.ensureHermetic();
    try {
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Future<void> pumpView(
    WidgetTester tester,
    Widget widget, {
    Size size = const Size(1920, 3000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
        home: Scaffold(body: widget),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('THREADSTOCK STOCK ADJUSTMENT LOCATION-SCOPE FIX SUITE', () {
    testWidgets(
      '1. Adjustment defaults to current app location (elegant), never "All Locations"',
      (tester) async {
        final locElegant = await locationRepo.createLocation(
          name: 'elegant',
          businessId: 'biz_fashion',
        );
        await locationRepo.createLocation(
          name: 'Winst sai kalyan',
          businessId: 'biz_fashion',
        );

        CurrentBusinessService.instance.setCurrentLocationId(locElegant.id);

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
          locationId: locElegant.id,
          openingStock: 0,
        );

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Header and banner must show 'elegant', never 'All Locations'
        expect(find.text('All Locations'), findsNothing);
        expect(find.textContaining('elegant'), findsWidgets);
      },
    );

    testWidgets(
      '2. "All Locations" cannot be adjustment mutation target; dropdowns contain only concrete locations',
      (tester) async {
        final loc1 = await locationRepo.createLocation(name: 'elegant');
        await locationRepo.createLocation(name: 'Winst sai kalyan');

        final prod = await productRepo.publishProduct(
          businessId: loc1.businessId,
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          locationId: loc1.id,
          openingStock: 0,
        );

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: loc1.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Move to Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Open Step 2 location dropdown
        final locDropdown = find.byKey(const ValueKey('location_dropdown'));
        expect(locDropdown, findsOneWidget);
        await tester.tap(locDropdown);
        await tester.pumpAndSettle();

        // Verify "All Locations" is NOT in the dropdown items
        expect(find.text('All Locations'), findsNothing);
        expect(find.text('elegant'), findsWidgets);
        expect(find.text('Winst sai kalyan'), findsWidgets);
      },
    );

    testWidgets(
      '3 & 4. Product4 @ elegant (Stock: 0, Variant: 0) and Product4 @ Winst sai kalyan (Stock: 96, Variant: 96)',
      (tester) async {
        final locElegant = await locationRepo.createLocation(name: 'elegant');
        final locWinst = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
        );

        final prod = await productRepo.publishProduct(
          businessId: locElegant.businessId,
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          locationId: locWinst.id,
          openingStock: 96,
        );

        final variants = ProductRepository.getFallbackVariants(prod.id);
        final varId = variants.first.id;

        // Set stock: Winst = 96, elegant = 0 (no row)
        ProductRepository.setFallbackInventory('${varId}_${locWinst.id}', 96);
        ProductRepository.setFallbackInventory('${varId}_${locElegant.id}', 0);

        // 1. Open with elegant as adjustment location
        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: locElegant.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Product-level stock and variant stock must both be 0
        expect(find.text('Stock: 0 units'), findsOneWidget);
        expect(find.text('Stock: 96 units'), findsNothing);
        expect(find.textContaining('Available: 0 units'), findsOneWidget);

        // 2. Open with Winst as adjustment location
        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: locWinst.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Product-level stock and variant stock must both be 96
        expect(find.text('Stock: 96 units'), findsOneWidget);
        expect(find.textContaining('Available: 96 units'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Location switch (elegant -> Winst -> elegant) reloads balances with no stale quantity',
      (tester) async {
        final locElegant = await locationRepo.createLocation(name: 'elegant');
        final locWinst = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
        );

        final prod = await productRepo.publishProduct(
          businessId: locElegant.businessId,
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          locationId: locWinst.id,
          openingStock: 96,
        );

        final variants = ProductRepository.getFallbackVariants(prod.id);
        final varId = variants.first.id;
        ProductRepository.setFallbackInventory('${varId}_${locWinst.id}', 96);
        ProductRepository.setFallbackInventory('${varId}_${locElegant.id}', 0);

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: locElegant.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Initial elegant: 0
        expect(find.text('Stock: 0 units'), findsOneWidget);
        expect(find.textContaining('Available: 0 units'), findsOneWidget);

        // Switch location to Winst sai kalyan in Step 1 via top dropdown
        final locDropdown = find.byKey(
          const ValueKey('adjustment_location_dropdown'),
        );
        expect(locDropdown, findsOneWidget);
        await tester.tap(locDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Winst sai kalyan').last);
        await tester.pumpAndSettle();

        // Balances reloaded to 96
        expect(find.text('Stock: 96 units'), findsOneWidget);
        expect(find.textContaining('Available: 96 units'), findsOneWidget);

        // Switch back to elegant
        await tester.tap(locDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('elegant').last);
        await tester.pumpAndSettle();

        // Balances reloaded to 0 without any stale 96
        expect(find.text('Stock: 0 units'), findsOneWidget);
        expect(find.textContaining('Available: 0 units'), findsOneWidget);
      },
    );

    testWidgets(
      '6. Multi-variant product (Product3) product-level stock equals sum of its variants at selected location only',
      (tester) async {
        final loc1 = await locationRepo.createLocation(name: 'elegant');
        final loc2 = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
        );

        final prod = await productRepo.publishProduct(
          businessId: loc1.businessId,
          name: 'Product3',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 3000,
          retailPriceCents: 8000,
          sku: 'PROD3-VAR-1',
          trackStockLevels: true,
          locationId: loc1.id,
          openingStock: 10,
        );

        final v2 = ProductVariant(
          id: 'prod3_var_2',
          productId: prod.id,
          sku: 'PROD3-VAR-2',
          color: 'Blue',
          size: 'M',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        ProductRepository.addFallbackVariant(prod.id, v2);

        final v1Id = ProductRepository.getFallbackVariants(prod.id).first.id;

        // elegant: Var1 = 10, Var2 = 25 (Total = 35)
        ProductRepository.setFallbackInventory('${v1Id}_${loc1.id}', 10);
        ProductRepository.setFallbackInventory('${v2.id}_${loc1.id}', 25);

        // Winst: Var1 = 40, Var2 = 60 (Total = 100)
        ProductRepository.setFallbackInventory('${v1Id}_${loc2.id}', 40);
        ProductRepository.setFallbackInventory('${v2.id}_${loc2.id}', 60);

        // 1. At elegant: product stock = 35
        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: loc1.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        expect(find.text('Stock: 35 units'), findsOneWidget);
        expect(find.text('Stock: 100 units'), findsNothing);

        // 2. At Winst: product stock = 100
        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: loc2.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        expect(find.text('Stock: 100 units'), findsOneWidget);
        expect(find.text('Stock: 35 units'), findsNothing);
      },
    );

    testWidgets(
      '7. Missing balance treated as genuine 0; backend failure treated as error with Retry button',
      (tester) async {
        final loc = await locationRepo.createLocation(name: 'elegant');

        final prod = await productRepo.publishProduct(
          businessId: loc.businessId,
          name: 'Product Zero',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'PZ-01',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 0,
        );

        // Genuine 0 balance: normal repo with 0 stock
        await pumpView(
          tester,
          StockAdjustmentView(
            key: const ValueKey('normal_zero_view'),
            initialProductId: prod.id,
            initialLocationId: loc.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Should display Available: 0 units, NOT 'Unable to load stock'
        expect(find.textContaining('Available: 0 units'), findsOneWidget);
        expect(find.text('Unable to load stock'), findsNothing);

        // Now test backend failure
        final failingRepo = FailingBalanceInventoryRepository();
        failingRepo.failNextBalance = true;

        await pumpView(
          tester,
          StockAdjustmentView(
            key: const ValueKey('failing_balance_view'),
            initialProductId: prod.id,
            initialLocationId: loc.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: failingRepo,
          ),
        );

        // Should show 'Unable to load stock' and 'Retry', NOT 0 units
        expect(find.text('Unable to load stock'), findsWidgets);
        expect(find.text('Retry'), findsWidgets);

        // Continue button should be disabled when in error state
        final continueBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Continue'),
        );
        expect(continueBtn.onPressed, isNull);

        // Recovery via Retry
        failingRepo.failNextBalance = false;
        await tester.tap(find.text('Retry').first);
        await tester.pumpAndSettle();
        expect(find.text('Unable to load stock'), findsNothing);
        expect(find.textContaining('Available: 0 units'), findsOneWidget);
      },
    );

    testWidgets(
      '8. Review step and summary card display exact location and correct quantities',
      (tester) async {
        final loc = await locationRepo.createLocation(name: 'elegant');
        final prod = await productRepo.publishProduct(
          businessId: loc.businessId,
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 0,
        );

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: loc.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Step 1 -> Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Select Restock & 10
        await tester.tap(find.byKey(const ValueKey('reason_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restock').last);
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const ValueKey('input_add')), '10');
        await tester.pumpAndSettle();

        // Step 2 -> Step 3
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        await tester.pumpAndSettle();

        // Review step displays exact location: elegant
        expect(find.text('Location'), findsWidgets);
        expect(find.text('elegant'), findsWidgets);
        expect(find.text('Current Stock'), findsWidgets);
        expect(find.text('0 units'), findsWidgets);
        expect(find.text('+10 units'), findsWidgets);
        expect(find.text('10 units'), findsWidgets);
      },
    );

    testWidgets(
      '9. adjust_stock RPC receives authoritative location_id; single location mutation',
      (tester) async {
        final locElegant = await locationRepo.createLocation(name: 'elegant');
        final locWinst = await locationRepo.createLocation(
          name: 'Winst sai kalyan',
        );

        final prod = await productRepo.publishProduct(
          businessId: locElegant.businessId,
          name: 'Product4',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 5000,
          sku: 'BR-PRO-97589-BLK-XS',
          trackStockLevels: true,
          locationId: locWinst.id,
          openingStock: 96,
        );

        final vId = ProductRepository.getFallbackVariants(prod.id).first.id;
        ProductRepository.setFallbackInventory('${vId}_${locWinst.id}', 96);
        ProductRepository.setFallbackInventory('${vId}_${locElegant.id}', 0);

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            initialLocationId: locElegant.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Step 1 -> Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Enter +10
        await tester.tap(find.byKey(const ValueKey('reason_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Opening Stock').last);
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const ValueKey('input_add')), '10');
        await tester.pumpAndSettle();

        // Step 2 -> Step 3
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        await tester.pumpAndSettle();

        // Confirm Adjustment
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Adjustment'),
        );
        await tester.pumpAndSettle();

        // Success banner
        expect(find.text('Stock updated successfully'), findsOneWidget);

        // Verify fallback inventory: elegant is now 10, Winst sai kalyan is STILL 96!
        final elegantBalance =
            ProductRepository.localFallbackInventory['${vId}_${locElegant.id}'];
        final winstBalance =
            ProductRepository.localFallbackInventory['${vId}_${locWinst.id}'];

        expect(elegantBalance, 10);
        expect(winstBalance, 96);
      },
    );
  });
}
