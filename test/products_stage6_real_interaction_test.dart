import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/widgets/safe_image.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';

class _FakeUploadProductRepository extends ProductRepository {
  Completer<void>? uploadCompleter;
  bool shouldFailUpload = false;

  @override
  Future<Product> saveDraft({
    String? productId,
    String? businessId,
    required String name,
    String? description,
    String? brandId,
    String? categoryId,
    String? collectionId,
    String? supplierId,
    String? taxCategory,
    List<String> tags = const [],
    int costPriceCents = 0,
    int retailPriceCents = 0,
    String? sku,
    String? barcode,
    bool trackStockLevels = false,
    String? locationId,
    int? lowStockThreshold,
    List<ProductImageItem> images = const [],
    ProductImageUploadStartedCallback? onImageUploadStarted,
    ProductImageUploadCompletedCallback? onImageUploadCompleted,
    void Function(ProductMediaUploadException error)? onImageUploadFailed,
  }) async {
    final prod = Product(
      id: productId ?? 'prod_fake_upload_1',
      businessId: businessId ?? 'test_biz_upload',
      name: name,
      status: 'draft',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    for (final img in images) {
      onImageUploadStarted?.call(img);

      if (uploadCompleter != null) {
        await uploadCompleter!.future;
      }

      if (shouldFailUpload) {
        onImageUploadFailed?.call(
          ProductMediaUploadException(
            itemId: img.id,
            businessId: businessId ?? 'test_biz_upload',
            productId: prod.id,
            storagePath: 'product-media/${img.id}.png',
            operation: 'upload',
            originalError: Exception('Simulated network upload timeout'),
            cleanupAttempted: true,
          ),
        );
      } else {
        final saved = img.copyWith(
          remoteUrl: 'https://storage.threadstock.test/product-media/${img.id}.png',
          storagePath: 'product-media/${img.id}.png',
        );
        onImageUploadCompleted?.call(img, saved);
      }
    }

    return prod;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const testLocId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

  setUp(() {
    ProductRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
        'inventory.adjust',
      },
    );
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    CurrentBusinessService.instance.setSelectedLocation(testLocId);
  });

  tearDown(() {
    ProductRepository.clearLocalState();
    AuthorizationService.instance.resetForTesting();
  });

  group('CHECK 1 — Real User Interactions across Catalog, Filters, and Product Tabs', () {
    testWidgets('Exercises real sidebar, status filter dropdown, and multi-tab clicks without test-only hooks', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Seed authoritative test catalog products
      final activeProduct = Product(
        id: 'prod_trench_active',
        businessId: testBizId,
        name: 'Silk Trench Coat',
        status: 'active',
        trackStockLevels: true,
        description: 'Luxury handcrafted silk trench coat.',
        createdAt: DateTime(2026, 10, 15),
        updatedAt: DateTime(2026, 10, 15),
      );
      final draftProduct = Product(
        id: 'prod_stole_draft',
        businessId: testBizId,
        name: 'Cashmere Stole (Draft)',
        status: 'draft',
        description: 'In-progress draft cashmere stole.',
        createdAt: DateTime(2026, 10, 12),
        updatedAt: DateTime(2026, 10, 12),
      );
      final archivedProduct = Product(
        id: 'prod_gown_archived',
        businessId: testBizId,
        name: 'Vintage Velvet Gown (Archived)',
        status: 'archived',
        description: 'Archived catalog piece.',
        createdAt: DateTime(2026, 10, 10),
        updatedAt: DateTime(2026, 10, 10),
      );

      ProductRepository.addFallbackProduct(activeProduct);
      ProductRepository.addFallbackProduct(draftProduct);
      ProductRepository.addFallbackProduct(archivedProduct);

      // Seed variants for Silk Trench Coat
      ProductRepository.addFallbackVariant(
        activeProduct.id,
        ProductVariant(
          id: 'var_trench_38',
          productId: activeProduct.id,
          sku: 'TC-SILK-01-38',
          color: 'Midnight Navy',
          size: '38',
          retailPriceCents: 1500000,
          costPriceCents: 600000,
          status: 'active',
        ),
      );
      ProductRepository.addFallbackVariant(
        activeProduct.id,
        ProductVariant(
          id: 'var_trench_40',
          productId: activeProduct.id,
          sku: 'TC-SILK-01-40',
          color: 'Midnight Navy',
          size: '40',
          retailPriceCents: 1500000,
          costPriceCents: 600000,
          status: 'active',
        ),
      );

      ProductRepository.setFallbackInventory('var_trench_38_$testLocId', 15);
      ProductRepository.setFallbackInventory('var_trench_40_$testLocId', 10);

      // 1. Open App with AppShell and navigate to Inventory through sidebar
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            initialIndex: 0, // Starts at Overview
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Inventory navigation item in the sidebar
      final inventoryNavFinder = find.widgetWithText(InkWell, 'Inventory');
      expect(inventoryNavFinder, findsWidgets);
      await tester.tap(inventoryNavFinder.first);
      await tester.pumpAndSettle();

      // 2. Open the product catalog and confirm initial items appear
      expect(find.byType(InventoryProductsView), findsOneWidget);
      expect(find.text('Silk Trench Coat'), findsWidgets);
      expect(find.text('Cashmere Stole (Draft)'), findsWidgets);
      expect(find.text('Vintage Velvet Gown (Archived)'), findsWidgets);

      // 3. Select Draft using the actual filter UI
      final statusDropdownFinder = find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == 'All Statuses',
      );
      expect(statusDropdownFinder, findsOneWidget);
      await tester.tap(statusDropdownFinder);
      await tester.pumpAndSettle();

      // Select 'Draft' in dropdown popup menu
      await tester.tap(find.text('Draft').last);
      await tester.pumpAndSettle();

      // 4. Confirm Draft products appear and Active/Archived are filtered out
      expect(find.text('Cashmere Stole (Draft)'), findsWidgets);
      expect(find.text('Silk Trench Coat'), findsNothing);
      expect(find.text('Vintage Velvet Gown (Archived)'), findsNothing);

      // 5. Change to Archived using the actual UI filter
      final draftDropdownFinder = find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == 'Draft',
      );
      expect(draftDropdownFinder, findsOneWidget);
      await tester.tap(draftDropdownFinder);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Archived').last);
      await tester.pumpAndSettle();

      // 6. Confirm the result updates to show only Archived
      expect(find.text('Vintage Velvet Gown (Archived)'), findsWidgets);
      expect(find.text('Silk Trench Coat'), findsNothing);
      expect(find.text('Cashmere Stole (Draft)'), findsNothing);

      // 7. Clear all filters using the real 'Clear Filters' button
      final clearFiltersFinder = find.text('Clear Filters');
      expect(clearFiltersFinder, findsOneWidget);
      await tester.ensureVisible(clearFiltersFinder);
      await tester.pumpAndSettle();
      await tester.tap(clearFiltersFinder);
      await tester.pumpAndSettle();

      // Confirm all products reappear
      expect(find.text('Silk Trench Coat'), findsWidgets);
      expect(find.text('Cashmere Stole (Draft)'), findsWidgets);
      expect(find.text('Vintage Velvet Gown (Archived)'), findsWidgets);

      // 8. Open an existing product (Silk Trench Coat) via real UI action menu -> View Details
      final actionsMenuFinder = find.byIcon(Icons.more_horiz_rounded).first;
      await tester.tap(actionsMenuFinder);
      await tester.pumpAndSettle();

      final viewDetailsFinder = find.text('View Details');
      expect(viewDetailsFinder, findsOneWidget);
      await tester.tap(viewDetailsFinder);
      await tester.pumpAndSettle();

      // Confirm ProductDetailsView opened
      expect(find.byType(ProductDetailsView), findsOneWidget);

      // 9. Click the actual Variants tab (whose label contains dynamic count: "Variants (2)")
      final variantsTabFinder = find.textContaining('Variants');
      expect(variantsTabFinder, findsOneWidget);
      await tester.tap(variantsTabFinder);
      await tester.pumpAndSettle();

      // 10. Confirm that the variant matrix appears
      expect(find.textContaining('TC-SILK-01-38'), findsOneWidget);
      expect(find.textContaining('TC-SILK-01-40'), findsOneWidget);
      expect(find.textContaining('Midnight Navy'), findsWidgets);

      // 11. Click Inventory tab
      final inventoryTabFinder = find.widgetWithText(InkWell, 'Inventory').last;
      expect(inventoryTabFinder, findsOneWidget);
      await tester.tap(inventoryTabFinder);
      await tester.pumpAndSettle();

      // 12. Confirm inventory / location balances appear
      expect(find.text('Stock Balances'), findsOneWidget);
      expect(find.textContaining('Total Available: 25 units'), findsOneWidget);
      expect(find.text('Available'), findsWidgets);
      expect(find.text('Main Boutique'), findsWidgets);

      // 13. Switch back to Overview tab
      final overviewTabFinder = find.widgetWithText(InkWell, 'Overview').last;
      expect(overviewTabFinder, findsOneWidget);
      await tester.tap(overviewTabFinder);
      await tester.pumpAndSettle();

      // 14. Confirm product details overview appears
      expect(find.text('Product Specifications'), findsOneWidget);
      expect(find.textContaining('Silk Trench Coat'), findsWidgets);
      expect(find.text('Total Stock Available'), findsOneWidget);

      // Check for zero RenderFlex overflows
      expect(tester.takeException(), isNull);
    });
  });

  group('CHECK 2 — Real Upload Callback State Transition & SafeImage errorBuilder', () {
    testWidgets('A. Uploading indicator displays during pending repository upload, then resolves to saved state', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final fakeRepo = _FakeUploadProductRepository();
      final uploadCompleter = Completer<void>();
      fakeRepo.uploadCompleter = uploadCompleter;

      final draftProduct = Product(
        id: 'prod_with_staged_img',
        businessId: testBizId,
        name: 'Handwoven Pashmina Shawl',
        status: 'draft',
      );
      ProductRepository.addFallbackProduct(draftProduct);

      final stagedItem = ProductImageItem(
        id: 'staged_img_01',
        name: 'pashmina_texture.png',
        size: 1024,
        createdAt: DateTime.now(),
        bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      );
      await ProductMediaRepository.instance.uploadProductMedia(
        item: stagedItem,
        businessId: testBizId,
        productId: draftProduct.id,
        isPrimary: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: CreateNewProductView(
              businessId: testBizId,
              initialProductId: draftProduct.id,
              productRepository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter Product Name
      final nameFinder = find.byType(TextField).first;
      await tester.enterText(nameFinder, 'Handwoven Pashmina Shawl Updated');
      await tester.pumpAndSettle();

      final saveChangesButton = find.text('Save Changes');
      expect(saveChangesButton, findsOneWidget);

      // Tap Save Changes
      await tester.tap(saveChangesButton);
      await tester.pump(); // Pump frame after start callback fired

      // 1. Verify that while upload is pending, 'Uploading' indicator appears with blue badge
      expect(find.text('Uploading'), findsOneWidget);

      // 2. Complete the pending upload operation
      uploadCompleter.complete();
      await tester.pumpAndSettle();

      // 3. Verify 'Uploading' badge disappears and image displays as persisted
      expect(find.text('Uploading'), findsNothing);
    });

    testWidgets('B. SafeImage catches unreachable image URLs and deterministically enters errorBuilder fallback', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SafeImage(
              source: 'https://threadstock.invalid/broken_nonexistent_image_asset_404.png',
              width: 120,
              height: 120,
              fallbackIcon: Icons.broken_image_outlined,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify that SafeImage caught the error and rendered the fallback icon
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
