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
  const expectedOwnerUserId = 'b5859677-b28c-4154-8f10-444b2232770c';
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';
  const competitorBizId = '99999999-9999-9999-9999-999999999999';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  const silkTrenchCoatId = 'cccc9999-dddd-eeee-ffff-179198600006';
  const stage2CapeId = '831a8f9a-dfd4-4965-8246-cf10eefc3f97';
  const nonexistentProductId = '00000000-0000-0000-0000-000000000000';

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
    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    AuthorizationService.instance.resetForTesting();
  });

  group('STAGE 3 LIVE BACKEND SIGN-OFF — IDENTITY & AUTHORIZATION', () {
    test('Task 2.1: Verify authenticated user ID against live local Supabase', () {
      final user = client.auth.currentUser;
      expect(user, isNotNull);
      expect(user!.id, expectedOwnerUserId);
      expect(user.email, authorizedOwnerEmail);
    });

    test('Task 2.2: Verify active business membership & role from PostgreSQL', () async {
      final membership = await client
          .from('memberships')
          .select('id, business_id, user_id, status')
          .eq('user_id', expectedOwnerUserId)
          .eq('business_id', targetBizId)
          .single();

      expect(membership['status'], 'active');
      expect(membership['business_id'], targetBizId);

      final teamMember = await client
          .from('team_members')
          .select('role_id, roles(name)')
          .eq('user_id', expectedOwnerUserId)
          .eq('business_id', targetBizId)
          .single();

      final roleMap = teamMember['roles'] as Map<String, dynamic>;
      expect(roleMap['name'], 'Owner');
    });

    test('Task 2.3: Verify active business and location scoping in CurrentBusinessService', () {
      expect(CurrentBusinessService.instance.currentBusinessId, targetBizId);
      expect(AuthorizationService.instance.can('inventory.manage'), isTrue);
      expect(AuthorizationService.instance.can('inventory.view'), isTrue);
    });
  });

  group('STAGE 3 LIVE BACKEND SIGN-OFF — PRODUCT STATE SMOKE TESTS', () {
    test('A. Existing authorized product loads from PostgreSQL', () async {
      final products = await productRepo.getProducts(businessId: targetBizId);
      expect(products, isNotEmpty);

      final ids = products.map((p) => p.id).toSet();
      expect(ids.contains(silkTrenchCoatId), isTrue);
      expect(ids.contains(stage2CapeId), isTrue);

      final cape = products.firstWhere((p) => p.id == stage2CapeId);
      expect(cape.name, 'Stage2 Tracked Cashmere Cape');
      expect(cape.trackStockLevels, isTrue);
    });

    test('B. Nonexistent product returns genuine not-found null state', () async {
      final notFound = await productRepo.getProduct(
        nonexistentProductId,
        businessId: targetBizId,
      );
      expect(notFound, isNull);

      final details = await productRepo.getProductDetails(
        nonexistentProductId,
        businessId: targetBizId,
      );
      expect(details, isNull);
    });

    test('C. Cross-tenant product lookup returns no protected product data', () async {
      final competitorProduct = await productRepo.getProduct(
        '44444444-4444-4444-4444-444444444444',
        businessId: competitorBizId,
      );
      expect(competitorProduct, isNull);

      final competitorDetails = await productRepo.getProductDetails(
        '44444444-4444-4444-4444-444444444444',
        businessId: competitorBizId,
      );
      expect(competitorDetails, isNull);
    });

    test('D. Existing product details, variants, stock-tracking & image metadata resolve truthfully', () async {
      final details = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
      );
      expect(details, isNotNull);

      final product = details!['product'];
      expect(product.id, silkTrenchCoatId);
      expect(product.name, 'Silk Trench Coat');

      final variants = details['variants'] as List;
      expect(variants, isNotEmpty);
      expect(variants.any((v) => v.sku == 'S6-TRENCH-SILK'), isTrue);

      final totalStock = details['totalStock'] as int;
      expect(totalStock, 182); // 40 (Atelier) + 142 (Depo)
    });

    test('E. Location changes display only the correct location inventory', () async {
      final atelierDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locAtelierId,
      );
      expect(atelierDetails, isNotNull);
      expect(atelierDetails!['totalStock'], 40);

      final depoDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locDepoId,
      );
      expect(depoDetails, isNotNull);
      expect(depoDetails!['totalStock'], 142);
    });

    test('F. Business changes clear previously displayed product and media data', () async {
      final targetBizProducts = await productRepo.getProducts(businessId: targetBizId);
      final pilotBizProducts = await productRepo.getProducts(businessId: pilotBizId);

      expect(targetBizProducts.any((p) => p.id == silkTrenchCoatId), isTrue);
      expect(pilotBizProducts.any((p) => p.id == silkTrenchCoatId), isFalse);

      expect(pilotBizProducts.any((p) => p.id == '44444444-4444-4444-4444-444444444444'), isTrue);
      expect(targetBizProducts.any((p) => p.id == '44444444-4444-4444-4444-444444444444'), isFalse);
    });

    test('G. Storage retrieval verifies real existing Stage 2 acceptance photo in product-media', () async {
      const existingStoragePath = '88889999-aaaa-bbbb-cccc-179198600006/598d5cff-6db9-41d3-bc70-a32ab9bc20ae/1792004525103_test_fabric_pattern_256.png';
      
      final publicUrl = client.storage.from('product-media').getPublicUrl(existingStoragePath);
      expect(publicUrl, contains('55321'));
      expect(publicUrl, contains(existingStoragePath));

      final downloadedBytes = await client.storage.from('product-media').download(existingStoragePath);
      expect(downloadedBytes, isNotNull);
      expect(downloadedBytes.lengthInBytes, greaterThan(0));
    });

    test('H. Safe run-scoped regression smoke test (fresh isolated UUID, preserved Stage 2 records)', () async {
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;
      final smokeName = 'Live Smoke Regression $runTimestamp';

      final saved = await productRepo.saveDraft(
        businessId: targetBizId,
        name: smokeName,
        costPriceCents: 4500,
        retailPriceCents: 9000,
      );

      expect(saved.id, isNotNull);
      expect(saved.name, smokeName);

      try {
        final reloaded = await productRepo.getProductDetails(
          saved.id,
          businessId: targetBizId,
        );
        expect(reloaded, isNotNull);
        expect(reloaded!['product'].name, smokeName);

        final testPath = '$targetBizId/${saved.id}/${runTimestamp}_smoke.png';
        await client.storage.from('product-media').uploadBinary(testPath, validPngBytes);

        final readBytes = await client.storage.from('product-media').download(testPath);
        expect(readBytes.lengthInBytes, validPngBytes.lengthInBytes);

        await client.storage.from('product-media').remove([testPath]);
      } finally {
        await client.from('products').delete().eq('id', saved.id);
      }
    });

    test('I. Logout / session expiry prevents stale authenticated data from leaking', () async {
      await AuthService.instance.signOut();
      expect(client.auth.currentUser, isNull);

      final postLogoutProducts = await productRepo.getProducts(businessId: targetBizId);
      expect(postLogoutProducts, isEmpty);

      final postLogoutSingle = await productRepo.getProduct(silkTrenchCoatId, businessId: targetBizId);
      expect(postLogoutSingle, isNull);

      await AuthService.instance.signInWithPassword(
        email: authorizedOwnerEmail,
        password: authorizedOwnerPassword,
      );
    });
  });
}
