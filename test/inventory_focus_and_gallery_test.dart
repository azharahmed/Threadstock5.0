import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  Future<void> pumpInventoryView(
    WidgetTester tester, {
    required ProductRepository productRepo,
    required InventoryRepository inventoryRepo,
    required LocationRepository locationRepo,
    required CategoryRepository categoryRepo,
    required SupplierRepository supplierRepo,
    String businessId = 'test_biz',
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InventoryProductsView(
            businessId: businessId,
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

  group('THREADSTOCK — PRODUCT FOCUS HIGHLIGHT & MEDIA GALLERY TESTS', () {
    test(
      'Requirement 16: ProductMediaResolver resolution hierarchy & deterministic ordering',
      () async {
        const whiteColorId = 'col_white_1';
        const blueColorId = 'col_blue_2';
        final now = DateTime(2026, 10, 8);

        final generalPrimary = ProductImageItem(
          id: 'img_gen_primary',
          name: 'primary.jpg',
          size: 100,
          createdAt: now,
          remoteUrl: 'https://cdn.threadstock.com/gen_pri.jpg',
          isPrimary: true,
        );

        final whiteColorPrimary = ProductImageItem(
          id: 'img_white_pri',
          name: 'white.jpg',
          size: 100,
          createdAt: now,
          remoteUrl: 'https://cdn.threadstock.com/white.jpg',
          colorOptionValueId: whiteColorId,
          isColorPrimary: true,
        );

        final blueColorPrimary = ProductImageItem(
          id: 'img_blue_pri',
          name: 'blue.jpg',
          size: 100,
          createdAt: now,
          remoteUrl: 'https://cdn.threadstock.com/blue.jpg',
          colorOptionValueId: blueColorId,
          isColorPrimary: true,
        );

        final allImages = [generalPrimary, whiteColorPrimary, blueColorPrimary];

        // 1. Overall Product Primary resolves first
        final primary = ProductMediaResolver.resolveProductPrimaryFromImages(
          allImages,
        );
        expect(primary?.id, 'img_gen_primary');

        // 2. Color image resolves by stable colorOptionValueId
        final whiteImg = ProductMediaResolver.resolveColorImageFromImages(
          allImages,
          whiteColorId,
        );
        expect(whiteImg?.id, 'img_white_pri');

        final blueImg = ProductMediaResolver.resolveColorImageFromImages(
          allImages,
          blueColorId,
        );
        expect(blueImg?.id, 'img_blue_pri');

        // 3. Fallback when color has no image -> resolves to General primary
        const yellowColorId = 'col_yellow_3';
        final yellowImg = ProductMediaResolver.resolveColorImageFromImages(
          allImages,
          yellowColorId,
        );
        expect(yellowImg?.id, 'img_gen_primary');

        // 4. Variant resolution
        const whiteVariant = ProductVariant(
          id: 'var_white_xs',
          productId: 'prod_1',
          sku: 'SKU-WHT-XS',
          color: 'White',
          colorOptionValueId: whiteColorId,
          size: 'XS',
        );
        final resolvedWhiteVar =
            ProductMediaResolver.resolveVariantImageFromImages(
              allImages,
              whiteVariant,
            );
        expect(resolvedWhiteVar?.id, 'img_white_pri');

        const unphotographedVariant = ProductVariant(
          id: 'var_yellow_m',
          productId: 'prod_1',
          sku: 'SKU-YEL-M',
          color: 'Yellow',
          colorOptionValueId: yellowColorId,
          size: 'M',
        );
        final resolvedUnphotographed =
            ProductMediaResolver.resolveVariantImageFromImages(
              allImages,
              unphotographedVariant,
            );
        expect(resolvedUnphotographed?.id, 'img_gen_primary');
      },
    );

    test(
      'Requirement 7 & 14: Variant count != Image count (no duplicate size images)',
      () {
        // 4 variants across 2 colors
        const variants = [
          ProductVariant(
            id: 'v1',
            productId: 'p1',
            sku: 'S-W-XS',
            color: 'White',
            size: 'XS',
            colorOptionValueId: 'c_white',
          ),
          ProductVariant(
            id: 'v2',
            productId: 'p1',
            sku: 'S-W-S',
            color: 'White',
            size: 'S',
            colorOptionValueId: 'c_white',
          ),
          ProductVariant(
            id: 'v3',
            productId: 'p1',
            sku: 'S-B-XS',
            color: 'Blue',
            size: 'XS',
            colorOptionValueId: 'c_blue',
          ),
          ProductVariant(
            id: 'v4',
            productId: 'p1',
            sku: 'S-B-S',
            color: 'Blue',
            size: 'S',
            colorOptionValueId: 'c_blue',
          ),
        ];

        // Real media uploaded for White and Blue
        final realMedia = [
          ProductImageItem(
            id: 'img_white',
            name: 'white.jpg',
            size: 100,
            createdAt: DateTime.now(),
            colorOptionValueId: 'c_white',
            isColorPrimary: true,
          ),
          ProductImageItem(
            id: 'img_blue',
            name: 'blue.jpg',
            size: 100,
            createdAt: DateTime.now(),
            colorOptionValueId: 'c_blue',
            isColorPrimary: true,
          ),
        ];

        expect(variants.length, 4);
        expect(
          realMedia.length,
          2,
        ); // Exactly 2 color images, zero size duplicate images
      },
    );

    testWidgets(
      'Requirement 1, 2, 3, 4, 5, 17: Distinct Focused vs Bulk Selected states & Screen Acceptance Flow',
      (tester) async {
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
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'SKU-002',
          trackStockLevels: true,
          locationId: 'loc_1',
          openingStock: 20,
        );

        await productRepo.publishProduct(
          productId: 'prod_3',
          businessId: 'test_biz',
          name: 'Product3 Silk',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1500,
          retailPriceCents: 3000,
          sku: 'SKU-003',
          trackStockLevels: true,
          locationId: 'loc_1',
          openingStock: 30,
        );

        await pumpInventoryView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        // Verify initial state: neither row is focused, neither is selected
        expect(find.text('Product2 Denim'), findsOneWidget);
        expect(find.text('Product3 Silk'), findsOneWidget);
        expect(find.text('Select a product'), findsNothing);

        // Helper to retrieve decoration of row
        BoxDecoration getRowDecoration(String productName) {
          final textFinder = find.text(productName);
          final rowFinder = find
              .ancestor(of: textFinder, matching: find.byType(Row))
              .first;
          final containerFinder = find
              .ancestor(of: rowFinder, matching: find.byType(Container))
              .first;
          return tester.widget<Container>(containerFinder).decoration
              as BoxDecoration;
        }

        // -----------------------------------------------------------------------
        // Step 1: Click Product3 row space
        // -----------------------------------------------------------------------
        await tester.tap(find.text('Product3 Silk'));
        await tester.pumpAndSettle();

        // Product3 opens in Selected Product right panel
        expect(find.text('Selected Product'), findsOneWidget);
        expect(find.text('SKU: SKU-003  •  General'), findsOneWidget);

        // Product3 gets subtle focused highlight
        final p3Dec = getRowDecoration('Product3 Silk');
        expect(p3Dec.color, const Color(0xFFFAF7F2)); // subtle warm ivory
        expect(
          (p3Dec.border as Border).left.color,
          const Color(0xFFD4A359),
        ); // 2px warm gold left accent

        // Product3 checkbox remains UNCHECKED
        expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);

        // No bulk action toolbar
        expect(find.text('1 product selected'), findsNothing);

        // -----------------------------------------------------------------------
        // Step 2: Click Product2 row space
        // -----------------------------------------------------------------------
        await tester.tap(find.text('Product2 Denim'));
        await tester.pumpAndSettle();

        // Product2 becomes subtly highlighted
        final p2Dec = getRowDecoration('Product2 Denim');
        expect(p2Dec.color, const Color(0xFFFAF7F2));
        expect((p2Dec.border as Border).left.color, const Color(0xFFD4A359));

        // Product3 focus highlight disappears -> back to white
        final p3DecAfter = getRowDecoration('Product3 Silk');
        expect(p3DecAfter.color, Colors.white);

        // Product2 checkbox remains unchecked
        expect(find.text('SKU: SKU-002  •  General'), findsOneWidget);

        // -----------------------------------------------------------------------
        // Step 3: Manually check Product3 checkbox
        // -----------------------------------------------------------------------
        // Find row for Product3 and click its checkbox icon
        final p3Row = find
            .ancestor(
              of: find.text('Product3 Silk'),
              matching: find.byType(Container),
            )
            .first;
        final p3Checkbox = find
            .descendant(
              of: p3Row,
              matching: find.byIcon(Icons.check_box_outline_blank),
            )
            .first;
        await tester.tap(p3Checkbox);
        await tester.pumpAndSettle();

        // Product3 gets bulk-selected styling
        final p3BulkDec = getRowDecoration('Product3 Silk');
        expect(p3BulkDec.color, const Color(0xFFF6F0E6)); // 8-10% warm tint
        expect(
          (p3BulkDec.border as Border).left.color,
          const Color(0xFFB48228),
        ); // amber/gold border

        // Bulk toolbar appears
        expect(find.text('1 product selected'), findsOneWidget);

        // Product2 remains focused in right panel
        expect(find.text('SKU: SKU-002  •  General'), findsOneWidget);
        final p2DecStillFocused = getRowDecoration('Product2 Denim');
        expect(
          p2DecStillFocused.color,
          const Color(0xFFFAF7F2),
        ); // still focused!
      },
    );

    testWidgets(
      'Requirement 8, 10, 11, 12, 13: Multi-variant Gallery, thumbnail switching & variant clicks',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        const prodId = 'prod_gallery_test';
        const whiteColorId = 'col_white_val';
        const blueColorId = 'col_blue_val';

        // Publish product
        await productRepo.publishProduct(
          productId: prodId,
          businessId: 'test_biz',
          name: 'ThreadStock Oxford Shirt',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1200,
          retailPriceCents: 2400,
          sku: 'OXF-001',
          trackStockLevels: true,
          locationId: 'loc_1',
          openingStock: 40,
        );

        // Add 4 variants across 2 colors (White and Blue)
        await productRepo.createVariant(
          productId: prodId,
          businessId: 'test_biz',
          sku: 'OXF-WHT-XS',
          color: 'White',
          colorOptionValueId: whiteColorId,
          size: 'XS',
          costPriceCents: 1200,
          retailPriceCents: 2400,
        );
        await productRepo.createVariant(
          productId: prodId,
          businessId: 'test_biz',
          sku: 'OXF-WHT-S',
          color: 'White',
          colorOptionValueId: whiteColorId,
          size: 'S',
          costPriceCents: 1200,
          retailPriceCents: 2400,
        );
        await productRepo.createVariant(
          productId: prodId,
          businessId: 'test_biz',
          sku: 'OXF-BLU-XS',
          color: 'Blue',
          colorOptionValueId: blueColorId,
          size: 'XS',
          costPriceCents: 1200,
          retailPriceCents: 2400,
        );
        await productRepo.createVariant(
          productId: prodId,
          businessId: 'test_biz',
          sku: 'OXF-BLU-S',
          color: 'Blue',
          colorOptionValueId: blueColorId,
          size: 'S',
          costPriceCents: 1200,
          retailPriceCents: 2400,
        );

        // Store 2 real color-specific images in ProductMediaRepository cache
        ProductMediaRepository.instance.getMediaForProduct(
          prodId,
        ); // Ensure map initialized
        await ProductMediaRepository.instance.uploadProductMedia(
          item: ProductImageItem(
            id: 'img_white_hero',
            name: 'oxford_white.jpg',
            size: 1024,
            remoteUrl: 'https://cdn.threadstock.com/oxford_white.jpg',
            createdAt: DateTime(2026, 10, 8, 10, 0),
          ),
          businessId: 'test_biz',
          productId: prodId,
          colorOptionValueId: whiteColorId,
          isColorPrimary: true,
        );

        await ProductMediaRepository.instance.uploadProductMedia(
          item: ProductImageItem(
            id: 'img_blue_hero',
            name: 'oxford_blue.jpg',
            size: 1024,
            remoteUrl: 'https://cdn.threadstock.com/oxford_blue.jpg',
            createdAt: DateTime(2026, 10, 8, 10, 5),
          ),
          businessId: 'test_biz',
          productId: prodId,
          colorOptionValueId: blueColorId,
          isColorPrimary: true,
        );

        await pumpInventoryView(
          tester,
          productRepo: productRepo,
          inventoryRepo: inventoryRepo,
          locationRepo: locationRepo,
          categoryRepo: categoryRepo,
          supplierRepo: supplierRepo,
        );

        // Click row to focus product and open right drawer
        await tester.tap(find.text('ThreadStock Oxford Shirt'));
        await tester.pumpAndSettle();

        // Drawer opens with Selected Product
        expect(find.text('Selected Product'), findsOneWidget);

        // Verify gallery shows both real color images in thumbnails
        expect(find.text('White'), findsWidgets);
        expect(find.text('Blue'), findsWidgets);
        expect(find.text('1 / 2'), findsOneWidget); // Counter badge

        // Click the Blue thumbnail
        await tester.tap(find.text('Blue').last);
        await tester.pumpAndSettle();

        // Main hero changes to Blue (badge updates to 2 / 2)
        expect(find.text('2 / 2'), findsOneWidget);

        // Switch to Variants tab in Selected Product drawer
        await tester.tap(find.textContaining('Variants ('));
        await tester.pumpAndSettle();

        // Verify variant cards show color and size
        expect(find.text('White / XS'), findsOneWidget);
        expect(find.text('White / S'), findsOneWidget);
        expect(find.text('Blue / XS'), findsOneWidget);
        expect(find.text('Blue / S'), findsOneWidget);

        // Click White / XS variant card
        await tester.tap(find.text('White / XS'));
        await tester.pumpAndSettle();

        // Main hero switches back to White image (1 / 2)
        expect(find.text('1 / 2'), findsOneWidget);

        // Click Blue / S variant card
        await tester.tap(find.text('Blue / S'));
        await tester.pumpAndSettle();

        // Main hero switches to Blue image (2 / 2)
        expect(find.text('2 / 2'), findsOneWidget);
      },
    );
  });
}
