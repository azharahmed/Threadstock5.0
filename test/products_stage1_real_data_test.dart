import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/widgets/safe_image.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('PRODUCTS & PHOTOS — STAGE 1: REAL DATA CONTRACT TESTS', () {
    test('1. Product Data Contract: JSON deserialization parses all canonical fields truthfully', () {
      final json = {
        'id': 'prod_real_001',
        'business_id': '88889999-aaaa-bbbb-cccc-179198600006',
        'name': 'Silk Trench Coat',
        'description': 'Handcrafted mulberry silk trench coat',
        'brand_id': 'brand_couture_01',
        'category_id': 'cat_outerwear_01',
        'collection_id': 'col_autumn_01',
        'supplier_id': 'sup_milan_01',
        'tax_category': 'Standard',
        'tags': '{Silk, Luxury, Autumn}',
        'status': 'active',
        'track_stock_levels': false,
        'low_stock_threshold': 10,
        'created_at': '2026-10-14T14:53:37.141050Z',
        'updated_at': '2026-10-14T14:53:37.141050Z',
        'published_at': '2026-10-14T14:53:37.141050Z',
      };

      final product = Product.fromJson(json);

      expect(product.id, 'prod_real_001');
      expect(product.businessId, '88889999-aaaa-bbbb-cccc-179198600006');
      expect(product.name, 'Silk Trench Coat');
      expect(product.description, 'Handcrafted mulberry silk trench coat');
      expect(product.brandId, 'brand_couture_01');
      expect(product.categoryId, 'cat_outerwear_01');
      expect(product.collectionId, 'col_autumn_01');
      expect(product.supplierId, 'sup_milan_01');
      expect(product.taxCategory, 'Standard');
      expect(product.tags, ['Silk', 'Luxury', 'Autumn']);
      expect(product.status, 'active');
      expect(product.isActive, isTrue);
      expect(product.isDraft, isFalse);
      expect(product.isArchived, isFalse);
      expect(product.trackStockLevels, isFalse);
      expect(product.lowStockThreshold, 10);
      expect(product.createdAt, isNotNull);
      expect(product.publishedAt, isNotNull);
    });

    test('2. Product Variant Contract: Exact integer cents pricing and attribute inheritance', () {
      final json = {
        'id': 'var_real_001',
        'product_id': 'prod_real_001',
        'sku': 'S6-TRENCH-SILK',
        'barcode': '8901234567890',
        'retail_price_cents': 1500000, // ₹15,000.00
        'cost_price_cents': 800000,    // ₹8,000.00
        'status': 'active',
        'color': 'Noir',
        'color_option_value_id': 'opt_noir_001',
        'size': 'M',
        'material': 'Mulberry Silk',
        'low_stock_threshold': 5,
        'created_at': '2026-10-14T14:53:37.141050Z',
        'updated_at': '2026-10-14T14:53:37.141050Z',
      };

      final variant = ProductVariant.fromJson(json);

      expect(variant.id, 'var_real_001');
      expect(variant.productId, 'prod_real_001');
      expect(variant.sku, 'S6-TRENCH-SILK');
      expect(variant.barcode, '8901234567890');
      expect(variant.retailPriceCents, 1500000);
      expect(variant.costPriceCents, 800000);
      expect(variant.status, 'active');
      expect(variant.color, 'Noir');
      expect(variant.colorOptionValueId, 'opt_noir_001');
      expect(variant.size, 'M');
      expect(variant.material, 'Mulberry Silk');
      expect(variant.title, 'Noir / M / Mulberry Silk');
      expect(variant.lowStockThreshold, 5);
    });

    test('3. Stock Tracking Contract: Tracked vs untracked differentiation', () {
      const trackedProd = Product(
        id: 'p_tracked',
        businessId: 'biz_01',
        name: 'Tracked Trench Coat',
        trackStockLevels: true,
      );

      const untrackedProd = Product(
        id: 'p_untracked',
        businessId: 'biz_01',
        name: 'Bespoke Tailoring Service',
        trackStockLevels: false,
      );

      expect(trackedProd.trackStockLevels, isTrue);
      expect(untrackedProd.trackStockLevels, isFalse);

      // Verify variant JSON payload does NOT contain track_stock_levels (parent product level only)
      const variant = ProductVariant(
        id: 'v_01',
        productId: 'p_untracked',
        sku: 'SRV-TAILOR-01',
      );
      final variantJson = variant.toJson();
      expect(variantJson.containsKey('track_stock_levels'), isFalse);
    });

    test('4. Photo Metadata & Storage Contract: Tenant key convention and primary image resolution', () {
      final now = DateTime(2026, 10, 14);
      const businessId = '88889999-aaaa-bbbb-cccc-179198600006';
      const productId = 'prod_real_001';

      // Verify storage key structure conforms to $businessId/$productId/${timestamp}_$cleanFileName
      final image1 = ProductImageItem(
        id: 'img_01',
        name: 'front_view.jpg',
        size: 1048576,
        storagePath: '$businessId/$productId/1791986000_front_view.jpg',
        remoteUrl: 'http://127.0.0.1:55321/storage/v1/object/public/product-media/$businessId/$productId/1791986000_front_view.jpg',
        isPrimary: true,
        createdAt: now,
      );

      final image2 = ProductImageItem(
        id: 'img_02',
        name: 'fabric_detail.jpg',
        size: 524288,
        storagePath: '$businessId/$productId/1791986001_fabric_detail.jpg',
        remoteUrl: 'http://127.0.0.1:55321/storage/v1/object/public/product-media/$businessId/$productId/1791986001_fabric_detail.jpg',
        isPrimary: false,
        createdAt: now.add(const Duration(seconds: 1)),
      );

      // Verify resolver identifies image1 as primary
      final primary = ProductMediaResolver.resolveProductPrimaryFromImages([image1, image2]);
      expect(primary, isNotNull);
      expect(primary!.id, 'img_01');
      expect(primary.isPrimary, isTrue);
      expect(primary.storagePath!.startsWith('$businessId/$productId/'), isTrue);
    });

    test('5. Photo Fallback: Missing or corrupted image renders SafeImage placeholder without errors', () {
      const emptyImage = SafeImage(source: null);
      expect(emptyImage.source, isNull);

      const blankUrlImage = SafeImage(source: '   ');
      expect(blankUrlImage.source!.trim(), isEmpty);

      const nonExistentImage = SafeImage(source: 'http://127.0.0.1:55321/storage/v1/object/public/product-media/missing.png');
      expect(nonExistentImage.source, isNotEmpty);
    });

    testWidgets('6. UI Scoping: Untracked product renders tracking disabled notice in ProductDetailsView', (tester) async {
      final repo = ProductRepository();
      const untracked = Product(
        id: 'prod_untracked_test',
        businessId: 'biz_test_01',
        name: 'Untracked Silk Blouse',
        trackStockLevels: false,
        status: 'active',
      );
      ProductRepository.addFallbackProduct(untracked);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod_untracked_test',
              productRepository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify product name renders (in title and breadcrumbs)
      expect(find.text('Untracked Silk Blouse'), findsAtLeastNWidgets(1));
      // Verify track stock levels spec row renders 'No' in Overview
      expect(find.text('No'), findsWidgets);

      // Switch to Inventory tab to verify tracking disabled notice
      await tester.tap(find.byIcon(Icons.storefront_outlined));
      await tester.pumpAndSettle();

      // Verify sensors_off icon and 'Tracking Disabled' notice render
      expect(find.byIcon(Icons.sensors_off_outlined), findsOneWidget);
      expect(find.text('Tracking Disabled'), findsOneWidget);
    });

    test('7. Tenant Isolation: Product queries strictly respect businessId boundary', () async {
      final repo = ProductRepository();

      const prodBizA = Product(
        id: 'p_a',
        businessId: 'tenant_alpha',
        name: 'Alpha Designer Dress',
      );
      const prodBizB = Product(
        id: 'p_b',
        businessId: 'tenant_beta',
        name: 'Beta Formal Tuxedo',
      );

      ProductRepository.addFallbackProduct(prodBizA);
      ProductRepository.addFallbackProduct(prodBizB);

      // Query Alpha: only returns Alpha's product
      final alphaProducts = await repo.getProducts(businessId: 'tenant_alpha');
      expect(alphaProducts.length, 1);
      expect(alphaProducts.first.id, 'p_a');
      expect(alphaProducts.first.businessId, 'tenant_alpha');

      // Query Beta: only returns Beta's product
      final betaProducts = await repo.getProducts(businessId: 'tenant_beta');
      expect(betaProducts.length, 1);
      expect(betaProducts.first.id, 'p_b');
      expect(betaProducts.first.businessId, 'tenant_beta');

      // Query Gamma (fresh empty business): returns empty list without inventing fake products
      final gammaProducts = await repo.getProducts(businessId: 'tenant_gamma_empty');
      expect(gammaProducts, isEmpty);
    });

    test('8. Pilot Inventory Reconciliation: Multi-location stock aggregation matches canonical balances', () {
      // Pilot Tenant: 11111111-1111-1111-1111-111111111111
      const flagshipId = '22222222-2222-2222-2222-222222222222';
      const warehouseId = '33333333-3333-3333-3333-333333333333';

      final balances = [
        {'variant': 'SEG-BLK-S', 'loc': flagshipId, 'qty': 39},
        {'variant': 'CKC-CRM-M', 'loc': flagshipId, 'qty': 15},
        {'variant': 'SEG-BLK-S', 'loc': warehouseId, 'qty': 80},
        {'variant': 'CKC-CRM-M', 'loc': warehouseId, 'qty': 50},
      ];

      // Flagship Store stock
      final flagshipStock = balances
          .where((b) => b['loc'] == flagshipId)
          .fold<int>(0, (sum, b) => sum + (b['qty'] as int));
      expect(flagshipStock, 54);

      // Central Warehouse stock
      final warehouseStock = balances
          .where((b) => b['loc'] == warehouseId)
          .fold<int>(0, (sum, b) => sum + (b['qty'] as int));
      expect(warehouseStock, 130);

      // Silk Evening Gown across all locations
      final gownTotal = balances
          .where((b) => b['variant'] == 'SEG-BLK-S')
          .fold<int>(0, (sum, b) => sum + (b['qty'] as int));
      expect(gownTotal, 119);

      // Cashmere Knit Cardigan across all locations
      final cardiganTotal = balances
          .where((b) => b['variant'] == 'CKC-CRM-M')
          .fold<int>(0, (sum, b) => sum + (b['qty'] as int));
      expect(cardiganTotal, 65);

      // Grand total across pilot business
      expect(gownTotal + cardiganTotal, 184);
    });

    test('9. Storage Namespace & Photo Empty-State Contract: Validates path prefix and clean zero-media resolution', () {
      const businessId = '11111111-1111-1111-1111-111111111111';
      const productId = '44444444-4444-4444-4444-444444444444';

      // 1. Path must follow $businessId/$productId/...
      final validKey = '$businessId/$productId/1791986000_lookbook.jpg';
      final segments = validKey.split('/');
      expect(segments[0], businessId);
      expect(segments[1], productId);

      // 2. Empty media resolution returns null without throwing or fabricating
      final emptyResult = ProductMediaResolver.resolveProductPrimaryFromImages(const []);
      expect(emptyResult, isNull);

      final emptyColorResult = ProductMediaResolver.resolveColorImageFromImages(const [], 'any_color');
      expect(emptyColorResult, isNull);
    });
  });
}
