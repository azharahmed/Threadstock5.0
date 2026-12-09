@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';
  const rivalEmail = 'rival@pilot.local';
  const rivalPassword = 'Test1234!';

  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const testCategoryId = '11119999-2222-3333-4444-179198600006';
  const testBrandId = '22229999-3333-4444-5555-179198600006';
  const testSupplierId = '00009999-1111-2222-3333-179198600006';
  const testColorOptionValueId = '33339999-4444-5555-6666-179198600006';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  final validPngBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
    0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
    0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
    0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  late SupabaseClient client;
  final productRepo = ProductRepository();
  final mediaRepo = ProductMediaRepository();

  // Scoped list of IDs created during this test run to ensure strict, narrow cleanup
  final List<String> runScopedProductIds = [];
  final List<String> runScopedStoragePaths = [];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    await AuthService.instance.signInWithPassword(
      email: authorizedOwnerEmail,
      password: authorizedOwnerPassword,
    );

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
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
  });

  tearDownAll(() async {
    // Narrowly clean up ONLY test-owned records created in this test run
    for (final path in runScopedStoragePaths) {
      try {
        await client.storage.from('product-media').remove([path]);
      } catch (_) {}
    }

    for (final pid in runScopedProductIds) {
      try {
        await client.from('product_media').delete().eq('product_id', pid);
        await client.from('product_variants').delete().eq('product_id', pid);
        await client.from('products').delete().eq('id', pid);
      } catch (_) {}
    }

    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    AuthorizationService.instance.resetForTesting();
  });

  group('STAGE 4: PRODUCT DATA PERSISTENCE (LIFECYCLE & CORE METADATA)', () {
    test('3.1 - 3.3: Create draft product and verify authoritative PostgreSQL persistence', () async {
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;
      final productName = 'Stage4 Silk Kaftan $runTimestamp';

      final draft = await productRepo.saveDraft(
        businessId: targetBizId,
        name: productName,
        description: 'Authentic 100% Mulberry Silk Kaftan for Summer 2026',
        categoryId: testCategoryId,
        brandId: testBrandId,
        tags: ['resort', 'silk', 'exclusive'],
        costPriceCents: 6500,
        retailPriceCents: 14500,
        trackStockLevels: true,
      );

      expect(draft.id, isNotNull);
      runScopedProductIds.add(draft.id);

      // Independent PostgreSQL read via PostgREST
      final row = await client
          .from('products')
          .select()
          .eq('id', draft.id)
          .single();

      expect(row['name'], productName);
      expect(row['description'], 'Authentic 100% Mulberry Silk Kaftan for Summer 2026');
      expect(row['category_id'], testCategoryId);
      expect(row['brand_id'], testBrandId);
      expect(row['status'], 'draft');
      expect(row['track_stock_levels'], isTrue);
      expect((row['tags'] as List).cast<String>(), containsAll(['resort', 'silk', 'exclusive']));

      // Reload via getProductDetails
      final details = await productRepo.getProductDetails(draft.id, businessId: targetBizId);
      expect(details, isNotNull);
      expect(details!['product'].name, productName);
      expect(details['categoryName'], 'Haute Outerwear');
      expect(details['brandName'], 'Atelier Threadstock');
    });

    test('3.7 - 3.9: Edit draft product, save changes, and verify update retains exact product ID', () async {
      final pid = runScopedProductIds.last;
      final updatedName = 'Stage4 Silk Kaftan (Embroidered Edition)';

      final updated = await productRepo.saveDraft(
        productId: pid,
        businessId: targetBizId,
        name: updatedName,
        description: 'Embroidered with gold zari threading',
        categoryId: testCategoryId,
        brandId: testBrandId,
        tags: ['resort', 'silk', 'zari', 'exclusive'],
        costPriceCents: 7500,
        retailPriceCents: 16500,
        trackStockLevels: true,
      );

      expect(updated.id, pid, reason: 'Product ID must be preserved across updates');

      // Independent PostgreSQL verification
      final row = await client
          .from('products')
          .select()
          .eq('id', pid)
          .single();

      expect(row['name'], updatedName);
      expect(row['description'], 'Embroidered with gold zari threading');
      expect((row['tags'] as List).cast<String>(), contains('zari'));
    });

    test('3.10 - 3.11: Publish draft product and verify active status and published timestamp', () async {
      final pid = runScopedProductIds.last;

      final published = await productRepo.publishProduct(
        productId: pid,
        businessId: targetBizId,
        name: 'Stage4 Silk Kaftan (Embroidered Edition)',
        categoryId: testCategoryId,
        brandId: testBrandId,
        supplierId: testSupplierId,
        taxCategory: 'standard',
        sku: 'S4-KAFTAN-ZARI',
        costPriceCents: 7500,
        retailPriceCents: 16500,
        trackStockLevels: true,
        tags: ['resort', 'silk', 'zari'],
      );

      expect(published.id, pid);
      expect(published.status, 'active');

      final row = await client
          .from('products')
          .select()
          .eq('id', pid)
          .single();

      expect(row['status'], 'active');
      expect(row['published_at'], isNotNull);
    });

    test('3.12 - 3.15: Archive product and restore back to active state', () async {
      final pid = runScopedProductIds.last;

      final archived = await productRepo.archiveProduct(pid);
      expect(archived?.status, 'archived');

      var row = await client
          .from('products')
          .select('status')
          .eq('id', pid)
          .single();
      expect(row['status'], 'archived');

      // Restore to active
      final restored = await productRepo.updateProductStatus(pid, 'active');
      expect(restored?.status, 'active');

      row = await client
          .from('products')
          .select('status')
          .eq('id', pid)
          .single();
      expect(row['status'], 'active');
    });
  });

  group('STAGE 4: VARIANT AND PRICE PERSISTENCE (EXACT INTEGER CENTS)', () {
    test('4.1 - 4.3: Persist 2 variants with distinct SKU, barcode, size, color and exact integer minor-unit pricing', () async {
      final pid = runScopedProductIds.last;
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      final v1Row = await client.from('product_variants').insert({
        'product_id': pid,
        'sku': 'S4-KF-BUR-S-$runTimestamp',
        'barcode': '89010001$runTimestamp',
        'color': 'Burgundy',
        'color_option_value_id': testColorOptionValueId,
        'size': 'S',
        'material': 'Silk',
        'retail_price_cents': 18500, // ₹185.00
        'cost_price_cents': 9200,   // ₹92.00
        'status': 'active',
      }).select().single();

      final v2Row = await client.from('product_variants').insert({
        'product_id': pid,
        'sku': 'S4-KF-BUR-M-$runTimestamp',
        'barcode': '89010002$runTimestamp',
        'color': 'Burgundy',
        'color_option_value_id': testColorOptionValueId,
        'size': 'M',
        'material': 'Silk',
        'retail_price_cents': 19500, // ₹195.00
        'cost_price_cents': 9800,   // ₹98.00
        'status': 'active',
      }).select().single();

      expect(v1Row['id'], isNotNull);
      expect(v2Row['id'], isNotNull);
      expect(v1Row['retail_price_cents'], 18500);
      expect(v2Row['retail_price_cents'], 19500);

      // Verify reload via getProductDetails
      final details = await productRepo.getProductDetails(pid, businessId: targetBizId);
      final variants = (details!['variants'] as List<ProductVariant>);
      expect(variants.length, greaterThanOrEqualTo(2));

      final v1 = variants.firstWhere((v) => v.id == v1Row['id']);
      expect(v1.retailPriceCents, 18500);
      expect(v1.costPriceCents, 9200);
      expect(v1.sku, 'S4-KF-BUR-S-$runTimestamp');
      expect(v1.size, 'S');

      final v2 = variants.firstWhere((v) => v.id == v2Row['id']);
      expect(v2.retailPriceCents, 19500);
      expect(v2.size, 'M');
    });

    test('4.4 - 4.8: Updating one variant price preserves the other variant price and variant status is independent', () async {
      final pid = runScopedProductIds.last;
      final details = await productRepo.getProductDetails(pid, businessId: targetBizId);
      final variants = (details!['variants'] as List<ProductVariant>);

      final v1 = variants.first;
      final v2 = variants.last;

      // Update v1 price and set v2 to inactive
      await client.from('product_variants').update({
        'retail_price_cents': 21000, // ₹210.00
      }).eq('id', v1.id);

      await client.from('product_variants').update({
        'status': 'inactive',
      }).eq('id', v2.id);

      // Independent read
      final reloadedV1 = await client.from('product_variants').select().eq('id', v1.id).single();
      final reloadedV2 = await client.from('product_variants').select().eq('id', v2.id).single();

      expect(reloadedV1['retail_price_cents'], 21000);
      expect(reloadedV2['retail_price_cents'], v2.retailPriceCents, reason: 'Variant 2 price must not be overwritten');
      expect(reloadedV2['status'], 'inactive');
      expect(reloadedV1['status'], 'active');

      // Product status remains active
      final prodRow = await client.from('products').select('status').eq('id', pid).single();
      expect(prodRow['status'], 'active');
    });
  });

  group('STAGE 4: STOCK TRACKING & MULTI-LOCATION PERSISTENCE', () {
    test('5.A & 5.B: Tracked and untracked configuration persists truthfully in PostgreSQL', () async {
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      final untrackedProduct = await productRepo.saveDraft(
        businessId: targetBizId,
        name: 'Stage4 Untracked Bespoke Service $runTimestamp',
        trackStockLevels: false,
      );
      runScopedProductIds.add(untrackedProduct.id);

      var row = await client.from('products').select('track_stock_levels').eq('id', untrackedProduct.id).single();
      expect(row['track_stock_levels'], isFalse);

      // Toggle tracking to true
      final toggled = await productRepo.toggleTracking(untrackedProduct.id, trackStockLevels: true);
      expect(toggled?.trackStockLevels, isTrue);

      row = await client.from('products').select('track_stock_levels').eq('id', untrackedProduct.id).single();
      expect(row['track_stock_levels'], isTrue);
    });

    test('5.E & 5.F: Location-based stock querying returns correct single-location balances and aggregates across All Locations', () async {
      // Test against Silk Trench Coat (existing verified multi-location inventory)
      const silkTrenchCoatId = 'cccc9999-dddd-eeee-ffff-179198600006';

      final allLocationsDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
      );
      expect(allLocationsDetails!['totalStock'], 182);

      final atelierDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locAtelierId,
      );
      expect(atelierDetails!['totalStock'], 40);

      final depoDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locDepoId,
      );
      expect(depoDetails!['totalStock'], 142);
    });
  });

  group('STAGE 4: REAL PHOTO & METADATA PERSISTENCE', () {
    test('6.1 - 6.5: Upload genuine image bytes to Supabase Storage and link product_media row', () async {
      final pid = runScopedProductIds.first;
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      final testItem = ProductImageItem(
        id: 'img_$runTimestamp',
        name: 'stage4_kaftan_front.png',
        size: validPngBytes.lengthInBytes,
        createdAt: DateTime.now(),
        bytes: validPngBytes,
      );

      final uploaded = await mediaRepo.uploadProductMedia(
        item: testItem,
        businessId: targetBizId,
        productId: pid,
        isPrimary: true,
        colorOptionValueId: testColorOptionValueId,
        isColorPrimary: true,
      );

      expect(uploaded.storagePath, isNotNull);
      runScopedStoragePaths.add(uploaded.storagePath!);

      // Confirm physical object in storage.objects
      final storageObjCount = await client
          .from('product_media')
          .select('id, storage_path, is_primary, is_color_primary, color_option_value_id')
          .eq('product_id', pid);

      expect(storageObjCount, isNotEmpty);
      final mediaRow = storageObjCount.first;
      expect(mediaRow['storage_path'], uploaded.storagePath);
      expect(mediaRow['is_primary'], isTrue);
      expect(mediaRow['is_color_primary'], isTrue);
      expect(mediaRow['color_option_value_id'], testColorOptionValueId);

      // Verify download of real bytes from Storage
      final downloaded = await client.storage.from('product-media').download(uploaded.storagePath!);
      expect(downloaded.lengthInBytes, validPngBytes.lengthInBytes);
    });

    test('6.6 - 6.7: Upload second photo as primary and verify previous photo is demoted', () async {
      final pid = runScopedProductIds.first;
      final runTimestamp = DateTime.now().millisecondsSinceEpoch + 10;

      final secondItem = ProductImageItem(
        id: 'img_second_$runTimestamp',
        name: 'stage4_kaftan_back.png',
        size: validPngBytes.lengthInBytes,
        createdAt: DateTime.now(),
        bytes: validPngBytes,
      );

      final secondUploaded = await mediaRepo.uploadProductMedia(
        item: secondItem,
        businessId: targetBizId,
        productId: pid,
        isPrimary: true,
      );

      runScopedStoragePaths.add(secondUploaded.storagePath!);

      final allMedia = await client
          .from('product_media')
          .select('id, storage_path, is_primary')
          .eq('product_id', pid)
          .order('is_primary', ascending: false);

      expect(allMedia.length, 2);
      expect(allMedia[0]['storage_path'], secondUploaded.storagePath);
      expect(allMedia[0]['is_primary'], isTrue);
      expect(allMedia[1]['is_primary'], isFalse, reason: 'First image must be demoted from primary');
    });
  });

  group('STAGE 4: SESSION & BUSINESS ISOLATION', () {
    test('8.1 - 8.3: Rival tenant cannot query private product metadata; Sign-out invalidates data', () async {
      final pid = runScopedProductIds.first;

      // Authenticate as rival tenant
      await AuthService.instance.signInWithPassword(
        email: rivalEmail,
        password: rivalPassword,
      );

      final rivalProduct = await productRepo.getProduct(pid, businessId: targetBizId);
      expect(rivalProduct, isNull, reason: 'Rival must not have access to private product of target business');

      final rivalDetails = await productRepo.getProductDetails(pid, businessId: targetBizId);
      expect(rivalDetails, isNull);

      // Sign out
      await AuthService.instance.signOut();
      expect(client.auth.currentUser, isNull);

      final loggedOutProduct = await productRepo.getProduct(pid, businessId: targetBizId);
      expect(loggedOutProduct, isNull);

      // Re-authenticate as authorized owner
      await AuthService.instance.signInWithPassword(
        email: authorizedOwnerEmail,
        password: authorizedOwnerPassword,
      );
    });
  });

  group('STAGE 4: FAILED SAVE & RETRY INTEGRITY', () {
    test('9.1 - 9.3: Invalid product fails before write; original database row remains untouched', () async {
      final pid = runScopedProductIds.first;
      final preRow = await client.from('products').select().eq('id', pid).single();

      // Empty name throws ArgumentError
      expect(
        () => productRepo.saveDraft(
          productId: pid,
          businessId: targetBizId,
          name: '   ',
          costPriceCents: 100,
          retailPriceCents: 200,
        ),
        throwsA(isA<ArgumentError>()),
      );

      final postRow = await client.from('products').select().eq('id', pid).single();
      expect(postRow['name'], preRow['name'], reason: 'Failed save must not modify persisted record');
      expect(postRow['updated_at'], preRow['updated_at']);
    });
  });

  group('STAGE 4: FIXTURE SAFETY & BASELINE PRESERVATION', () {
    test('10.1: Confirm existing Stage 2 acceptance products and media were NOT deleted', () async {
      const capeId = '831a8f9a-dfd4-4965-8246-cf10eefc3f97';
      const consultationId = 'a392df48-785c-4f74-9347-82e8f1324bb1';
      const kimonoId = '7a7e86a3-af86-4aa4-8cc5-5d4b320e6b8d';
      const acceptanceImagePath = '88889999-aaaa-bbbb-cccc-179198600006/598d5cff-6db9-41d3-bc70-a32ab9bc20ae/1792004525103_test_fabric_pattern_256.png';

      final cape = await client.from('products').select('id, name').eq('id', capeId).maybeSingle();
      expect(cape, isNotNull);
      expect(cape?['name'], 'Stage2 Tracked Cashmere Cape');

      final consult = await client.from('products').select('id, name').eq('id', consultationId).maybeSingle();
      expect(consult, isNotNull);
      expect(consult?['name'], 'Stage2 Bespoke Tailoring Consultation');

      final kimono = await client.from('products').select('id, name').eq('id', kimonoId).maybeSingle();
      expect(kimono, isNotNull);
      expect(kimono?['name'], 'Stage2 Test Silk Kimono');

      final acceptanceBytes = await client.storage.from('product-media').download(acceptanceImagePath);
      expect(acceptanceBytes.lengthInBytes, greaterThan(0));
    });
  });
}
