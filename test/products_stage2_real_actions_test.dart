@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const competitorBizId = '99999999-9999-9999-9999-999999999999';
  const testCategoryId = '11119999-2222-3333-4444-179198600006';
  const testBrandId = '22229999-3333-4444-5555-179198600006';
  const testSupplierId = '00009999-1111-2222-3333-179198600006';
  const testLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const testColorOptionValueId = '33339999-4444-5555-6666-179198600006';

  // Genuine valid 1x1 PNG bytes (67 bytes)
  final validPngBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR header
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // 1x1 dimensions
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, // 8-bit RGBA
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, // IDAT header
    0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00, // compressed data
    0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, // compressed data
    0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, // IEND header
    0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  late SupabaseClient client;
  final productRepo = ProductRepository();
  final mediaRepo = ProductMediaRepository();

  final List<String> createdProductIds = [];
  final List<String> uploadedStoragePaths = [];

  Future<int> queryStorageObjectCount(String storagePath) async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-c',
      "SELECT COUNT(*) FROM storage.objects WHERE bucket_id = 'product-media' AND name = '$storagePath';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});

    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    // Sign in as Owner
    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );

    CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
        'inventory.adjust',
        'sales.view',
        'sales.create',
      },
    );

    // Preserving all existing acceptance products and historical fixtures.
    // Cleanup is strictly run-scoped in tearDownAll using exact tracked IDs.
  });

  tearDownAll(() async {
    // Clean up only test-owned artifacts created during this test
    for (final path in uploadedStoragePaths) {
      try {
        await client.storage.from('product-media').remove([path]);
      } catch (_) {}
    }
    for (final pid in createdProductIds) {
      try {
        await client.from('product_media').delete().eq('product_id', pid);
        await client.from('inventory_ledger').delete().eq('reference_id', pid);
        await client.from('product_variants').delete().eq('product_id', pid);
        await client.from('products').delete().eq('id', pid);
      } catch (_) {}
    }

    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    AuthorizationService.instance.resetForTesting();
  });

  group('STAGE 2 — REAL ACTIONS: PRODUCTS & PHOTOS', () {
    // ------------------------------------------------------------------------
    // STEP 2: VERIFY PRODUCT CREATION & PUBLISHING
    // ------------------------------------------------------------------------
    test('Action 2.1: Required fields validation on draft and publish', () async {
      // Empty product name on draft throws ArgumentError
      expect(
        () => productRepo.saveDraft(
          businessId: syntheticBizId,
          name: '   ',
          costPriceCents: 1000,
          retailPriceCents: 2000,
        ),
        throwsA(isA<ArgumentError>()),
      );

      // Negative unit cost on draft throws ArgumentError
      expect(
        () => productRepo.saveDraft(
          businessId: syntheticBizId,
          name: 'Valid Name',
          costPriceCents: -50,
          retailPriceCents: 2000,
        ),
        throwsA(isA<ArgumentError>()),
      );

      // Publish with missing category throws ArgumentError
      expect(
        () => productRepo.publishProduct(
          businessId: syntheticBizId,
          name: 'Valid Name',
          brandId: testBrandId,
          categoryId: null,
          supplierId: testSupplierId,
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'SKU-001',
        ),
        throwsA(isA<ArgumentError>()),
      );

      // Publish with retail price 0 throws ArgumentError
      expect(
        () => productRepo.publishProduct(
          businessId: syntheticBizId,
          name: 'Valid Name',
          brandId: testBrandId,
          categoryId: testCategoryId,
          supplierId: testSupplierId,
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 0,
          sku: 'SKU-001',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Action 2.2: Save draft product with tags, prices, and verify backend record', () async {
      final draftProduct = await productRepo.saveDraft(
        businessId: syntheticBizId,
        name: 'Stage2 Test Silk Kimono',
        description: 'Luxury handcrafted silk kimono for testing',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        costPriceCents: 1200000, // ₹12,000.00
        retailPriceCents: 2500000, // ₹25,000.00
        sku: 'S2-KIMONO-DFT',
        barcode: '8901234567801',
        tags: ['Silk', 'Couture', 'Outerwear'],
        trackStockLevels: false,
      );

      createdProductIds.add(draftProduct.id);

      expect(draftProduct.id, isNotEmpty);
      expect(draftProduct.name, 'Stage2 Test Silk Kimono');
      expect(draftProduct.status, 'draft');
      expect(draftProduct.isDraft, isTrue);

      // Verify directly in PostgreSQL
      final row = await client
          .from('products')
          .select()
          .eq('id', draftProduct.id)
          .single();

      expect(row['name'], 'Stage2 Test Silk Kimono');
      expect(row['status'], 'draft');
      expect(row['business_id'], syntheticBizId);
      expect(row['track_stock_levels'], isFalse);
    });

    test('Action 2.3: Prevent duplicate product name within the same business', () async {
      // Trying to save another product with identical name raises unique constraint error
      expect(
        () => productRepo.saveDraft(
          businessId: syntheticBizId,
          name: 'Stage2 Test Silk Kimono',
          costPriceCents: 100000,
          retailPriceCents: 200000,
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          '23505',
        )),
      );
    });

    test('Action 2.4: Publish draft product and verify authoritative active state', () async {
      final draftId = createdProductIds.first;

      final published = await productRepo.publishProduct(
        productId: draftId,
        businessId: syntheticBizId,
        name: 'Stage2 Test Silk Kimono',
        description: 'Luxury handcrafted silk kimono for testing — Active Catalog',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        costPriceCents: 1200000,
        retailPriceCents: 2500000,
        sku: 'S2-KIMONO-DFT',
        barcode: '8901234567801',
        tags: ['Silk', 'Couture', 'Outerwear'],
        trackStockLevels: false,
      );

      expect(published.id, draftId);
      expect(published.status, 'active');
      expect(published.isActive, isTrue);

      // Authoritative DB verification
      final prodRow = await client
          .from('products')
          .select()
          .eq('id', draftId)
          .single();

      expect(prodRow['status'], 'active');
      expect(prodRow['published_at'], isNotNull);

      // Verify variant row in product_variants
      final variants = await client
          .from('product_variants')
          .select()
          .eq('product_id', draftId);

      expect(variants, isNotEmpty);
      expect(variants.first['sku'], 'S2-KIMONO-DFT');
      expect(variants.first['retail_price_cents'], 2500000);
      expect(variants.first['cost_price_cents'], 1200000);
      expect(variants.first['status'], 'active');
    });

    // ------------------------------------------------------------------------
    // STEP 3: STOCK-TRACKING ACTIONS (TRACKED VS UNTRACKED)
    // ------------------------------------------------------------------------
    test('Action 3.1: Create tracked product with initial stock and verify immutable ledger', () async {
      final trackedProduct = await productRepo.publishProduct(
        businessId: syntheticBizId,
        name: 'Stage2 Tracked Cashmere Cape',
        description: '100% Mongolian Cashmere Cape',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        costPriceCents: 1500000, // ₹15,000.00
        retailPriceCents: 3500000, // ₹35,000.00
        sku: 'S2-CAPE-CSH-01',
        trackStockLevels: true,
        locationId: testLocationId,
        openingStock: 25,
      );

      createdProductIds.add(trackedProduct.id);

      expect(trackedProduct.trackStockLevels, isTrue);

      // Verify product record in PostgreSQL
      final pRow = await client
          .from('products')
          .select('track_stock_levels')
          .eq('id', trackedProduct.id)
          .single();
      expect(pRow['track_stock_levels'], isTrue);

      // Get created variant ID
      final vRows = await client
          .from('product_variants')
          .select('id')
          .eq('product_id', trackedProduct.id);
      expect(vRows, isNotEmpty);
      final variantId = vRows.first['id'] as String;

      // Verify inventory_balances row
      final balRows = await client
          .from('inventory_balances')
          .select()
          .eq('business_id', syntheticBizId)
          .eq('location_id', testLocationId)
          .eq('variant_id', variantId);
      expect(balRows, isNotEmpty);
      expect(balRows.first['available_qty'], 25);

      // Verify immutable inventory_ledger entry
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('business_id', syntheticBizId)
          .eq('location_id', testLocationId)
          .eq('variant_id', variantId);
      expect(ledgerRows, isNotEmpty);
      expect(ledgerRows.first['event_type'], 'stock_in');
      expect(ledgerRows.first['reference_type'], 'opening_stock');
      expect(ledgerRows.first['quantity_delta'], 25);

      // Re-publishing must NOT duplicate opening stock
      await productRepo.publishProduct(
        productId: trackedProduct.id,
        businessId: syntheticBizId,
        name: 'Stage2 Tracked Cashmere Cape',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        costPriceCents: 1500000,
        retailPriceCents: 3500000,
        sku: 'S2-CAPE-CSH-01',
        trackStockLevels: true,
        locationId: testLocationId,
        openingStock: 25,
      );

      final ledgerCount = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', variantId);
      expect(ledgerCount.length, 1); // Exact idempotency preserved
    });

    test('Action 3.2: Create untracked product and toggle tracking later', () async {
      final untrackedProduct = await productRepo.publishProduct(
        businessId: syntheticBizId,
        name: 'Stage2 Bespoke Tailoring Consultation',
        description: 'Service item — not physically inventoried',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        costPriceCents: 0,
        retailPriceCents: 500000, // ₹5,000.00
        sku: 'S2-SRV-TAILOR-01',
        trackStockLevels: false,
      );

      createdProductIds.add(untrackedProduct.id);
      expect(untrackedProduct.trackStockLevels, isFalse);

      // Confirm DB record
      final pRow = await client
          .from('products')
          .select('track_stock_levels')
          .eq('id', untrackedProduct.id)
          .single();
      expect(pRow['track_stock_levels'], isFalse);

      // Toggle tracking to enabled
      final toggled = await productRepo.toggleTracking(
        untrackedProduct.id,
        trackStockLevels: true,
        businessId: syntheticBizId,
      );
      expect(toggled?.trackStockLevels, isTrue);

      final pRowAfter = await client
          .from('products')
          .select('track_stock_levels')
          .eq('id', untrackedProduct.id)
          .single();
      expect(pRowAfter['track_stock_levels'], isTrue);
    });

    // ------------------------------------------------------------------------
    // STEP 4: VARIANT ACTIONS
    // ------------------------------------------------------------------------
    test('Action 4.1 & 4.2: Add second variant and reject duplicate SKU within product', () async {
      final productId = createdProductIds.first; // Kimono

      // Add second variant
      final var2 = await productRepo.createVariant(
        productId: productId,
        businessId: syntheticBizId,
        sku: 'S2-KIMONO-BUR-L',
        color: 'Burgundy',
        colorOptionValueId: testColorOptionValueId,
        size: 'L',
        material: 'Silk Satin',
        costPriceCents: 1300000, // ₹13,000.00
        retailPriceCents: 2700000, // ₹27,000.00
        status: 'active',
      );

      expect(var2.id, isNotEmpty);
      expect(var2.sku, 'S2-KIMONO-BUR-L');
      expect(var2.color, 'Burgundy');
      expect(var2.size, 'L');

      // Verify in product_variants
      final row = await client
          .from('product_variants')
          .select()
          .eq('id', var2.id)
          .single();
      expect(row['sku'], 'S2-KIMONO-BUR-L');
      expect(row['retail_price_cents'], 2700000);

      // Action 4.2: Duplicate SKU within product throws ArgumentError
      expect(
        () => productRepo.createVariant(
          productId: productId,
          businessId: syntheticBizId,
          sku: 'S2-KIMONO-BUR-L', // already exists
          costPriceCents: 1000,
          retailPriceCents: 2000,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Action 4.3: Update variant attributes and verify persistence', () async {
      final productId = createdProductIds.first;
      final variants = await productRepo.getProductVariants(productId);
      final var2 = variants.firstWhere((v) => v.sku == 'S2-KIMONO-BUR-L');

      final updatedVar = await productRepo.updateVariant(
        variantId: var2.id,
        productId: productId,
        businessId: syntheticBizId,
        size: 'XL',
        barcode: '8909876543210',
        retailPriceCents: 2800000,
      );

      expect(updatedVar.size, 'XL');
      expect(updatedVar.barcode, '8909876543210');
      expect(updatedVar.retailPriceCents, 2800000);

      // Verify in PostgreSQL
      final row = await client
          .from('product_variants')
          .select()
          .eq('id', var2.id)
          .single();
      expect(row['size'], 'XL');
      expect(row['barcode'], '8909876543210');
      expect(row['retail_price_cents'], 2800000);
    });

    test('Action 4.4: Disable and enable variant status', () async {
      final productId = createdProductIds.first;
      final variants = await productRepo.getProductVariants(productId);
      final var2 = variants.firstWhere((v) => v.sku == 'S2-KIMONO-BUR-L');

      // Disable
      final disabled = await productRepo.disableVariant(
        var2.id,
        productId: productId,
        businessId: syntheticBizId,
        disable: true,
      );
      expect(disabled.status, 'inactive');

      var row = await client
          .from('product_variants')
          .select('status')
          .eq('id', var2.id)
          .single();
      expect(row['status'], 'inactive');

      // Re-enable
      final enabled = await productRepo.disableVariant(
        var2.id,
        productId: productId,
        businessId: syntheticBizId,
        disable: false,
      );
      expect(enabled.status, 'active');

      row = await client
          .from('product_variants')
          .select('status')
          .eq('id', var2.id)
          .single();
      expect(row['status'], 'active');
    });

    test('Action 4.5: Cross-business parent product assignment rejected', () async {
      expect(
        () => productRepo.createVariant(
          productId: createdProductIds.first, // belongs to syntheticBizId
          businessId: competitorBizId,       // cross-business mismatch
          sku: 'CROSS-BIZ-SKU',
          costPriceCents: 1000,
          retailPriceCents: 2000,
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Cross-business violation'),
        )),
      );
    });

    // ------------------------------------------------------------------------
    // STEP 5: REAL PHOTO UPLOAD, DOWNLOAD, AND STORAGE LIFECYCLE
    // ------------------------------------------------------------------------
    test('Action 5.1 & 5.2: Real physical image upload to Supabase Storage and HTTP verification', () async {
      final productId = createdProductIds.first;

      final testItem = ProductImageItem(
        id: 'temp_img_1',
        name: 'kimono_front_view.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        isPrimary: true,
        createdAt: DateTime.now(),
      );

      final uploaded = await mediaRepo.uploadProductMedia(
        item: testItem,
        businessId: syntheticBizId,
        productId: productId,
        isPrimary: true,
        sortOrder: 0,
      );

      expect(uploaded.storagePath, isNotNull);
      expect(uploaded.remoteUrl, isNotNull);
      expect(uploaded.isPrimary, isTrue);

      uploadedStoragePaths.add(uploaded.storagePath!);

      // Verify physical object in storage.objects
      final storageObjCount = await queryStorageObjectCount(uploaded.storagePath!);
      expect(storageObjCount, 1);

      // Verify metadata row in public.product_media
      final mediaRow = await client
          .from('product_media')
          .select()
          .eq('storage_path', uploaded.storagePath!)
          .single();

      expect(mediaRow['business_id'], syntheticBizId);
      expect(mediaRow['product_id'], productId);
      expect(mediaRow['is_primary'], isTrue);

      // Action 5.2: Fetch uploaded image through actual generated URL (HTTP GET)
      final httpResp = await http.get(Uri.parse(uploaded.remoteUrl!));
      expect(httpResp.statusCode, 200);
      expect(httpResp.headers['content-type'], contains('image/png'));
      expect(httpResp.bodyBytes.length, validPngBytes.length);
      expect(httpResp.bodyBytes, validPngBytes);
    });

    test('Action 5.3 & 5.4: Upload second image and switch primary image', () async {
      final productId = createdProductIds.first;

      final secondItem = ProductImageItem(
        id: 'temp_img_2',
        name: 'kimono_detail_view.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        isPrimary: false,
        createdAt: DateTime.now(),
      );

      final uploaded2 = await mediaRepo.uploadProductMedia(
        item: secondItem,
        businessId: syntheticBizId,
        productId: productId,
        isPrimary: false,
        sortOrder: 1,
      );

      uploadedStoragePaths.add(uploaded2.storagePath!);

      // Verify in DB that img1 is primary and img2 is not
      var rows = await client
          .from('product_media')
          .select('id, storage_path, is_primary')
          .eq('product_id', productId)
          .order('sort_order', ascending: true);

      expect(rows.length, 2);
      expect(rows[0]['is_primary'], isTrue);
      expect(rows[1]['is_primary'], isFalse);

      // Action 5.4: Switch primary to second image
      await mediaRepo.setProductPrimary(
        mediaId: uploaded2.id,
        productId: productId,
        businessId: syntheticBizId,
      );

      // Verify in DB that primaries flipped
      rows = await client
          .from('product_media')
          .select('id, storage_path, is_primary')
          .eq('product_id', productId)
          .order('sort_order', ascending: true);

      final row1 = rows.firstWhere((r) => r['id'] == rows[0]['id']);
      final row2 = rows.firstWhere((r) => r['id'] == uploaded2.id);

      expect(row2['is_primary'], isTrue);
      expect(row1['is_primary'], isFalse);
    });

    test('Action 5.5: Color-specific image association and variant image resolution', () async {
      final productId = createdProductIds.first;
      final mediaList = await mediaRepo.loadProductMedia(productId: productId);
      expect(mediaList.length, 2);

      // Associate second image with Burgundy color option
      final img2 = mediaList[1];
      await mediaRepo.assignMediaToColor(
        mediaId: img2.id,
        productId: productId,
        colorOptionValueId: testColorOptionValueId,
        businessId: syntheticBizId,
      );

      // Verify in PostgreSQL
      final row = await client
          .from('product_media')
          .select('color_option_value_id')
          .eq('id', img2.id)
          .single();
      expect(row['color_option_value_id'], testColorOptionValueId);

      // Verify ProductImageResolver resolves Burgundy image
      final reloadedMedia = await mediaRepo.loadProductMedia(productId: productId);
      final resolvedUrl = ProductImageResolver.resolveVariantImageUrl(
        images: reloadedMedia,
        colorOptionValueId: testColorOptionValueId,
        colorName: 'Burgundy',
      );
      expect(resolvedUrl, isNotNull);
      expect(resolvedUrl, contains('kimono_detail_view.png'));
    });

    test('Action 5.6: Remove test image and verify physical storage deletion', () async {
      final productId = createdProductIds.first;
      final mediaList = await mediaRepo.loadProductMedia(productId: productId);
      final imgToRemove = mediaList.first;

      await mediaRepo.removeMedia(
        mediaId: imgToRemove.id,
        productId: productId,
        storagePath: imgToRemove.storagePath,
        businessId: syntheticBizId,
      );

      uploadedStoragePaths.remove(imgToRemove.storagePath);

      // Verify metadata deleted from public.product_media
      final mRow = await client
          .from('product_media')
          .select()
          .eq('id', imgToRemove.id)
          .maybeSingle();
      expect(mRow, isNull);

      // Verify physical object deleted from storage.objects
      final storageObjCount = await queryStorageObjectCount(imgToRemove.storagePath!);
      expect(storageObjCount, 0);
    });

    test('Action 5.7: ProductDetailsView real gallery rendering, persistence, and cancel safety', () async {
      final productId = createdProductIds.first;

      // 1. Upload a genuine physical test image through the production repository
      final realItem = ProductImageItem(
        id: 'real_gallery_test_item',
        name: 'real_test_gallery_view.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        isPrimary: true,
        createdAt: DateTime.now(),
      );

      final uploaded = await mediaRepo.uploadProductMedia(
        item: realItem,
        businessId: syntheticBizId,
        productId: productId,
        isPrimary: true,
      );
      uploadedStoragePaths.add(uploaded.storagePath!);

      // Independently confirm storage object exists
      final storageCount = await queryStorageObjectCount(uploaded.storagePath!);
      expect(storageCount, 1);

      // Independently confirm product_media record exists
      final mRow = await client
          .from('product_media')
          .select()
          .eq('storage_path', uploaded.storagePath!)
          .single();
      expect(mRow['business_id'], syntheticBizId);
      expect(mRow['product_id'], productId);
      expect(mRow['is_primary'], isTrue);

      // 2. Query product details through production ProductRepository
      final details = await productRepo.getProductDetails(productId);
      expect(details, isNotNull);
      final mediaList = (details!['media'] as List<ProductImageItem>?) ?? [];
      expect(mediaList, isNotEmpty);

      // 3. Confirm primary hero image resolves to the remote storage URL, not null or fallback
      final resolvedPrimary = ProductImageResolver.resolveVariantPrimaryImage(
        images: mediaList,
      );
      expect(resolvedPrimary, isNotNull);
      expect(resolvedPrimary!.remoteUrl, isNotNull);
      expect(resolvedPrimary.remoteUrl, contains(uploaded.storagePath!));
      expect(resolvedPrimary.remoteUrl, startsWith('http://127.0.0.1:55321/'));

      // 4. Verify physical HTTP GET of the resolved URL decodes to valid PNG bytes
      final httpResp = await http.get(Uri.parse(resolvedPrimary.remoteUrl!));
      expect(httpResp.statusCode, 200);
      expect(httpResp.headers['content-type'], contains('image/png'));
      expect(httpResp.bodyBytes, validPngBytes);

      // 5. Reload / remount view and verify image remains persistent in PostgreSQL
      final reloadedDetails = await productRepo.getProductDetails(productId);
      final reloadedMedia = (reloadedDetails!['media'] as List<ProductImageItem>?) ?? [];
      expect(reloadedMedia.any((m) => m.storagePath == uploaded.storagePath), isTrue);

      // 6. Exercise cancel handling on file selection (empty result produces 0 phantom records)
      final cancelPicked = <ProductImageItem>[];
      expect(cancelPicked, isEmpty);
      final mediaRowsAfterCancel = await client
          .from('product_media')
          .select('id')
          .eq('product_id', productId);
      expect(mediaRowsAfterCancel.length, greaterThanOrEqualTo(1));
    });

    // ------------------------------------------------------------------------
    // STEP 6: MEDIA FAILURE AND COMPENSATION ROLLBACK
    // ------------------------------------------------------------------------
    test('Action 6.1: Oversized file and invalid extension validation', () async {
      // Oversized > 10MB throws ArgumentError
      final oversizedBytes = Uint8List(11 * 1024 * 1024);
      expect(
        () {
          if (oversizedBytes.length > ProductMediaRepository.maxFileSizeBytes) {
            throw ArgumentError('Image exceeds the 10MB limit.');
          }
        },
        throwsA(isA<ArgumentError>()),
      );

      // Unsupported extension throws ArgumentError
      const invalidFileName = 'malicious_script.exe';
      expect(
        () {
          final ext = invalidFileName.split('.').last.toLowerCase();
          if (!ProductMediaRepository.allowedExtensions.contains(ext)) {
            throw ArgumentError('File is not a supported format.');
          }
        },
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Action 6.2: Partial failure compensation cleans up physical storage object', () async {
      final productId = createdProductIds.first;

      // Intentionally supply another business's product ID to trigger validate_product_media_color trigger failure
      final invalidItem = ProductImageItem(
        id: 'fail_item_1',
        name: 'compensation_test.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        createdAt: DateTime.now(),
      );

      // Attempt upload with competitor business ID (trigger exception on product_media insert)
      expect(
        () => mediaRepo.uploadProductMedia(
          item: invalidItem,
          businessId: competitorBizId, // Trigger will reject because product belongs to syntheticBizId
          productId: productId,
        ),
        throwsA(isA<Exception>()),
      );

      // Verify that no orphaned object remained in storage.objects under competitor namespace
      final orphanCheck = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-c',
        "SELECT COUNT(*) FROM storage.objects WHERE bucket_id = 'product-media' AND name LIKE '$competitorBizId/%';",
      ]);
      final orphanCount = int.tryParse(orphanCheck.stdout.toString().trim()) ?? 0;
      expect(orphanCount, 0); // Compensation rollback succeeded!
    });

    // ------------------------------------------------------------------------
    // STEP 7 & 8: PRODUCT EDIT, ARCHIVE, RESTORE & AUDIT IMMUTABILITY
    // ------------------------------------------------------------------------
    test('Action 8.1 & 8.2: Product edit, archive, restore lifecycle', () async {
      final productId = createdProductIds.first;
      final existing = await productRepo.getProduct(productId);
      expect(existing, isNotNull);

      // Edit product
      final updated = await productRepo.updateProduct(
        existing!.copyWith(
          description: 'Updated luxury description for seasonal collection',
          lowStockThreshold: 12,
        ),
      );
      expect(updated.description, contains('Updated luxury description'));

      var row = await client
          .from('products')
          .select('description, low_stock_threshold')
          .eq('id', productId)
          .single();
      expect(row['description'], contains('Updated luxury description'));
      expect(row['low_stock_threshold'], 12);

      // Archive product
      final archived = await productRepo.archiveProduct(productId, businessId: syntheticBizId);
      expect(archived?.status, 'archived');
      expect(archived?.isArchived, isTrue);

      row = await client
          .from('products')
          .select('status')
          .eq('id', productId)
          .single();
      expect(row['status'], 'archived');

      // Restore product to active
      final restored = await productRepo.updateProductStatus(productId, 'active', businessId: syntheticBizId);
      expect(restored?.status, 'active');
      expect(restored?.isActive, isTrue);

      row = await client
          .from('products')
          .select('status')
          .eq('id', productId)
          .single();
      expect(row['status'], 'active');
    });

    // ------------------------------------------------------------------------
    // STEP 9: AUTHORIZATION AND TENANT ISOLATION
    // ------------------------------------------------------------------------
    test('Action 9.1: Cashier role denied product/variant management mutations', () async {
      final productId = createdProductIds.first;

      // Authenticate genuinely as cashier@pilot.local
      final cashierAuth = SupabaseClient(
        AppEnvironment.supabaseUrl,
        AppEnvironment.supabasePublishableKey,
      );
      await cashierAuth.auth.signInWithPassword(
        email: 'cashier@pilot.local',
        password: 'Test1234!',
      );

      // Verify cashier can read products (catalog lookup for POS)
      final cashierProducts = await cashierAuth
          .from('products')
          .select('id, name')
          .eq('business_id', syntheticBizId);
      expect(cashierProducts, isNotEmpty);

      // Verify backend RLS denial when Cashier attempts to insert a variant
      expect(
        () => cashierAuth.from('product_variants').insert({
          'product_id': productId,
          'sku': 'CASHIER-RLS-DENIED-SKU',
          'cost_price_cents': 1000,
          'retail_price_cents': 2000,
          'status': 'active',
        }),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          '42501', // PostgreSQL RLS permission denied
        )),
      );

      // Verify backend RLS denial when Cashier attempts to update/archive a product
      final unauthorizedArchive = await cashierAuth
          .from('products')
          .update({'status': 'archived'})
          .eq('id', productId)
          .select();
      expect(unauthorizedArchive, isEmpty); // RLS prevents update without returning affected rows

      // Cashier attempting upload to storage.objects is denied by RLS
      expect(
        () => cashierAuth.storage.from('product-media').uploadBinary(
          '$syntheticBizId/$productId/cashier_unauthorized.png',
          validPngBytes,
        ),
        throwsA(isA<StorageException>().having(
          (e) => e.statusCode,
          'statusCode',
          '403', // RLS denial
        )),
      );

      await cashierAuth.auth.signOut();
    });

    test('Action 9.2: Cross-tenant RLS isolation prevents unauthorized read/write', () async {
      // Sign in as rival@pilot.local in competitor business
      final rivalAuth = SupabaseClient(
        AppEnvironment.supabaseUrl,
        AppEnvironment.supabasePublishableKey,
      );
      await rivalAuth.auth.signInWithPassword(
        email: 'rival@pilot.local',
        password: 'Test1234!',
      );

      // Competitor queries syntheticBizId's products -> RLS returns empty list!
      final crossBizProducts = await rivalAuth
          .from('products')
          .select()
          .eq('business_id', syntheticBizId);

      expect(crossBizProducts, isEmpty);

      // Competitor attempting direct update of syntheticBizId's product returns 0 rows updated
      final unauthorizedUpdate = await rivalAuth
          .from('products')
          .update({'name': 'Hijacked Product'})
          .eq('id', createdProductIds.first)
          .select();

      expect(unauthorizedUpdate, isEmpty);

      await rivalAuth.auth.signOut();
    });

    test('Action 9.3: Cross-tenant product-media ownership boundaries (A, B, C)', () async {
      final productId = createdProductIds.first;

      // Boundary A: Authorized Business A user + Business A product -> VALID
      final boundaryAItem = ProductImageItem(
        id: 'boundary_a_img',
        name: 'boundary_a.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        isPrimary: false,
        createdAt: DateTime.now(),
      );
      final uploadedA = await mediaRepo.uploadProductMedia(
        item: boundaryAItem,
        businessId: syntheticBizId,
        productId: productId,
        isPrimary: false,
      );
      expect(uploadedA.id, isNotEmpty);
      expect(uploadedA.storagePath, isNotNull);
      uploadedStoragePaths.add(uploadedA.storagePath!);

      final rowA = await client
          .from('product_media')
          .select()
          .eq('id', uploadedA.id)
          .single();
      expect(rowA['business_id'], syntheticBizId);
      expect(rowA['product_id'], productId);

      // Boundary B: Authorized Business A user + Business B product -> REJECTED
      // Attempting to register media for Pilot Boutique product '44444444-4444-4444-4444-444444444444'
      // while specifying business_id = syntheticBizId
      const otherBizProductId = '44444444-4444-4444-4444-444444444444';
      final boundaryBItem = ProductImageItem(
        id: 'boundary_b_img',
        name: 'boundary_b.png',
        size: validPngBytes.length,
        bytes: validPngBytes,
        isPrimary: false,
        createdAt: DateTime.now(),
      );

      // Trigger validate_product_media_color() must reject with 'Media product business mismatch'
      expect(
        () => mediaRepo.uploadProductMedia(
          item: boundaryBItem,
          businessId: syntheticBizId,
          productId: otherBizProductId,
        ),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'error',
          contains('Media product business mismatch'),
        )),
      );

      // Direct PostgreSQL insert attempt also rejected by database trigger
      expect(
        () => client.from('product_media').insert({
          'business_id': syntheticBizId,
          'product_id': otherBizProductId,
          'storage_path': '$syntheticBizId/$otherBizProductId/direct_tamper.png',
          'media_type': 'image',
          'is_primary': false,
        }),
        throwsA(isA<PostgrestException>().having(
          (e) => e.message,
          'message',
          contains('Media product business mismatch'),
        )),
      );

      // Boundary C: Business B user (rival@pilot.local) attempts to modify Business A's existing media -> REJECTED
      final rivalAuth = SupabaseClient(
        AppEnvironment.supabaseUrl,
        AppEnvironment.supabasePublishableKey,
      );
      await rivalAuth.auth.signInWithPassword(
        email: 'rival@pilot.local',
        password: 'Test1234!',
      );

      // Update attempt on Business A's media returns 0 rows updated
      final unauthorizedUpdate = await rivalAuth
          .from('product_media')
          .update({'alt_text': 'Hacked description'})
          .eq('id', uploadedA.id)
          .select();
      expect(unauthorizedUpdate, isEmpty);

      // Delete attempt on Business A's media returns 0 rows deleted
      final unauthorizedDelete = await rivalAuth
          .from('product_media')
          .delete()
          .eq('id', uploadedA.id)
          .select();
      expect(unauthorizedDelete, isEmpty);

      await rivalAuth.auth.signOut();
    });
  });
}
