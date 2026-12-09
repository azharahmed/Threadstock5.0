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

void main() {
  late ProductRepository productRepo;
  late ProductMediaRepository mediaRepo;
  late LocationRepository locationRepo;
  late InventoryRepository inventoryRepo;
  late Directory testTempDir;

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    testTempDir = Directory.systemTemp.createTempSync('ts_stock_adj_redesign_');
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

  group('THREADSTOCK STOCK ADJUSTMENT UX REPAIR SUITE', () {
    testWidgets(
      '1. Typography and visual style adhere to clean sans-serif and ThreadStock aesthetic',
      (tester) async {
        final loc = await locationRepo.createLocation(
          name: 'Main Store',
          businessId: 'biz_style',
        );
        final prod = await productRepo.publishProduct(
          businessId: 'biz_style',
          name: 'Classic Oxford Shirt',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 1500,
          retailPriceCents: 4500,
          sku: 'OXF-SHT-01',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 100,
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

        // Verify no serif typography in functional UI text widgets
        final textWidgets = tester.widgetList<Text>(find.byType(Text));
        for (final tw in textWidgets) {
          if (tw.style?.fontFamily != null) {
            expect(
              tw.style!.fontFamily!.toLowerCase().contains('times') ||
                  tw.style!.fontFamily!.toLowerCase().contains('serif'),
              isFalse,
            );
          }
        }

        // Check 3 stage wizard presence
        expect(find.text('Select Product'), findsWidgets);
        expect(find.text('Adjustment Details'), findsWidgets);
        expect(find.text('Review & Confirm'), findsWidgets);
      },
    );

    testWidgets(
      '2. Stage navigation and Step 1: Product card & structured readable variant selector',
      (tester) async {
        final loc = await locationRepo.createLocation(
          name: 'Warehouse A',
          businessId: 'biz_step1',
        );
        final prod = await productRepo.publishProduct(
          businessId: 'biz_step1',
          name: 'Merino Wool Sweater',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 2500,
          retailPriceCents: 7500,
          sku: 'MWS-NAVY-M',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 50,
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

        // Verify product card does not only show raw UUID
        expect(find.text('Merino Wool Sweater'), findsOneWidget);
        expect(find.textContaining('SKU: MWS-NAVY-M'), findsWidgets);

        // Verify search input is present with correct placeholder
        expect(
          find.text('Search by product name, SKU or barcode...'),
          findsOneWidget,
        );

        // Advance to Step 2
        final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
        expect(continueBtn, findsOneWidget);
        await tester.tap(continueBtn);
        await tester.pumpAndSettle();

        // In Step 2: verify current available stock is prominent
        expect(find.text('Current Available Stock'), findsOneWidget);
        expect(find.text('50 units'), findsWidgets);
      },
    );

    testWidgets(
      '3. Step 2: Context-aware reasons, quantity entry, and delayed summary calculation',
      (tester) async {
        final loc = await locationRepo.createLocation(name: 'Flagship Store');
        final prod = await productRepo.publishProduct(
          businessId: loc.businessId,
          name: 'Chino Trousers',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 1200,
          retailPriceCents: 3600,
          sku: 'CHN-BEI-32',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 100,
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

        // Advance to Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Verify summary shows delayed placeholder before complete input (does NOT show +1 units)
        expect(
          find.text('Select a variant and enter adjustment details.'),
          findsOneWidget,
        );
        expect(find.text('+1 units'), findsNothing);

        // CTA is disabled before valid inputs
        final reviewBtn = find.widgetWithText(
          ElevatedButton,
          'Review Adjustment',
        );
        final reviewBtnWidget = tester.widget<ElevatedButton>(reviewBtn.first);
        expect(reviewBtnWidget.onPressed, isNull);

        // Select reason = Restock
        final reasonDropdown = find.byKey(const ValueKey('reason_dropdown'));
        await tester.tap(reasonDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restock').last);
        await tester.pumpAndSettle();

        // Enter quantity = 20
        final qtyInput = find.byKey(const ValueKey('input_add'));
        await tester.enterText(qtyInput, '20');
        await tester.pumpAndSettle();

        // Now summary should display calculated stock values
        expect(find.text('Stock Change'), findsWidgets);
        expect(find.text('+20 units'), findsWidgets);
        expect(find.text('New Available Stock'), findsWidgets);
        expect(find.text('120 units'), findsWidgets);

        // CTA is now enabled
        final reviewBtnActive = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        expect(reviewBtnActive.onPressed, isNotNull);
      },
    );

    testWidgets(
      '4. Step 3 Review & Confirm, authoritative adjustStock RPC execution, and live refresh',
      (tester) async {
        bool liveRefreshed = false;
        final loc = await locationRepo.createLocation(name: 'Main Hub');
        final prod = await productRepo.publishProduct(
          businessId: loc.businessId,
          name: 'Denim Jacket',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 3000,
          retailPriceCents: 9000,
          sku: 'DNM-JKT-L',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 100,
        );

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
            onAdjustStockCompleted: () => liveRefreshed = true,
          ),
        );

        // Step 1 -> Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Select Reason = Restock
        await tester.tap(find.byKey(const ValueKey('reason_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restock').last);
        await tester.pumpAndSettle();

        // Enter 20
        await tester.enterText(find.byKey(const ValueKey('input_add')), '20');
        await tester.pumpAndSettle();

        // Click Review Adjustment -> navigates to Step 3
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        await tester.pumpAndSettle();

        // Verify Step 3 Review Screen
        expect(find.text('Review Adjustment'), findsWidgets);
        expect(find.text('Denim Jacket'), findsWidgets);
        expect(find.text('+20 units'), findsWidgets);
        expect(find.text('120 units'), findsWidgets);
        expect(find.text('Restock'), findsWidgets);
        expect(find.widgetWithText(OutlinedButton, 'Back'), findsOneWidget);
        expect(
          find.widgetWithText(ElevatedButton, 'Confirm Adjustment'),
          findsOneWidget,
        );

        // Confirm Adjustment
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Adjustment'),
        );
        await tester.pumpAndSettle();

        // Verify success banner and live refresh callback
        expect(find.text('Stock updated successfully'), findsOneWidget);
        expect(find.textContaining('100 → 120 units'), findsWidgets);
        expect(liveRefreshed, isTrue);

        // Verify backend stock is now 120 in inventory repository fallback
        final vars = await productRepo.getProductVariants(prod.id);
        final key = '${vars.first.id}_${loc.id}';
        expect(ProductRepository.localFallbackInventory[key], equals(120));
      },
    );

    testWidgets(
      '5. Remove Stock flow: 120 -> 110, and Negative Stock Prevention (attempt 500 blocked)',
      (tester) async {
        final loc = await locationRepo.createLocation(name: 'Store 1');
        final prod = await productRepo.publishProduct(
          businessId: loc.businessId,
          name: 'Cotton Polo',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 800,
          retailPriceCents: 2400,
          sku: 'POLO-WHT-M',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 120,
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

        // Advance to Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Switch to Remove Stock
        await tester.tap(find.text('Remove Stock'));
        await tester.pumpAndSettle();

        // Enter 10
        await tester.enterText(
          find.byKey(const ValueKey('input_remove')),
          '10',
        );
        await tester.pumpAndSettle();

        // Select Remove Reason = Damage
        await tester.tap(find.byKey(const ValueKey('reason_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Damage').last);
        await tester.pumpAndSettle();

        // Verify summary shows 120 -> 110
        expect(find.text('-10 units'), findsWidgets);
        expect(find.text('110 units'), findsWidgets);

        // Go to Review and confirm
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Confirm Adjustment'),
        );
        await tester.pumpAndSettle();

        // Backend stock is now 110
        final vars = await productRepo.getProductVariants(prod.id);
        final key = '${vars.first.id}_${loc.id}';
        expect(ProductRepository.localFallbackInventory[key], equals(110));

        // Now attempt to remove 500 units (more than 110 available)
        await tester.tap(find.text('Adjust Another'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Remove Stock'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('input_remove')),
          '500',
        );
        await tester.pumpAndSettle();

        // Expect validation error message and disabled button
        expect(
          find.text('You cannot remove more than the available stock.'),
          findsOneWidget,
        );
        final reviewBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Review Adjustment').first,
        );
        expect(reviewBtn.onPressed, isNull);
      },
    );

    testWidgets(
      '6. Simplified audit trail note and Stock History navigation button',
      (tester) async {
        bool historyTapped = false;
        final loc = await locationRepo.createLocation(
          name: 'Store X',
          businessId: 'biz_audit',
        );
        final prod = await productRepo.publishProduct(
          businessId: 'biz_audit',
          name: 'Audit Product',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 500,
          retailPriceCents: 1500,
          sku: 'AUD-PROD-01',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 25,
        );

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
            onViewHistory: () => historyTapped = true,
          ),
        );

        // Verify simplified note is present without technical jargon
        expect(
          find.text('Every stock adjustment is recorded in Stock History.'),
          findsOneWidget,
        );
        expect(find.text('row-level locks'), findsNothing);
        expect(find.text('immutable ledger attribution'), findsNothing);

        // Verify View Stock History button triggers callback
        final historyBtn = find.text('View Stock History');
        expect(historyBtn, findsOneWidget);
        await tester.tap(historyBtn);
        await tester.pumpAndSettle();
        expect(historyTapped, isTrue);
      },
    );

    testWidgets(
      '7. Multiple locations requirement and variant switching balances',
      (tester) async {
        final loc1 = await locationRepo.createLocation(name: 'North Warehouse');
        await locationRepo.createLocation(name: 'South Store');

        // Create product with 2 variants
        final prod = await productRepo.publishProduct(
          businessId: loc1.businessId,
          name: 'Variant Dress',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 4000,
          retailPriceCents: 12000,
          sku: 'DRS-RED-S',
          trackStockLevels: true,
          locationId: loc1.id,
          openingStock: 40,
        );

        final v2 = ProductVariant(
          id: 'var_dress_blue_m',
          productId: prod.id,
          sku: 'DRS-BLU-M',
          color: 'Blue',
          size: 'M',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        ProductRepository.addFallbackVariant(prod.id, v2);
        ProductRepository.setFallbackInventory('${v2.id}_${loc1.id}', 80);

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // In Step 1: Switch variant dropdown to Blue / M
        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blue / M').last);
        await tester.pumpAndSettle();

        // Multiple locations exist -> location must be selected in Step 2
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        // Check location dropdown
        expect(find.text('Stock Location *'), findsOneWidget);

        // Select North Warehouse from location dropdown
        final locDropdown = find.byKey(const ValueKey('location_dropdown'));
        await tester.tap(locDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('North Warehouse').last);
        await tester.pumpAndSettle();

        // Current Available Stock updates to 80 units for Blue / M
        expect(find.text('80 units'), findsWidgets);
      },
    );

    testWidgets(
      '8. Responsive layout renders properly on mobile/tablet widths without overflow',
      (tester) async {
        final loc = await locationRepo.createLocation(
          name: 'Small Store',
          businessId: 'biz_resp',
        );
        final prod = await productRepo.publishProduct(
          businessId: 'biz_resp',
          name: 'Responsive Shirt',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 1000,
          retailPriceCents: 3000,
          sku: 'RSP-SHT-01',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 20,
        );

        // Pump on compact screen width (390px mobile viewport)
        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
          size: const Size(390, 844),
        );

        // Ensure no exceptions or RenderFlex overflows
        expect(tester.takeException(), isNull);
        expect(find.text('Stock Adjustment'), findsOneWidget);
      },
    );
  });
}
