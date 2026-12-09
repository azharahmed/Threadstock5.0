@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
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
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const otherBizId = '11111111-1111-1111-1111-111111111111';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  const silkTrenchCoatId = 'cccc9999-dddd-eeee-ffff-179198600006';
  const zeroVariantProductId = '4d270604-6921-46d7-8ac6-9f3e92a532ad';
  const zeroStockTrackedProductId = 'a392df48-785c-4f74-9347-82e8f1324bb1';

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
    CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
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
    AuthorizationService.instance.resetForTesting();
    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('STAGE 6 DATA-TRUTH & AUTHORITATIVE STATE VERIFICATION', () {
    test('Scenario A: Genuine product with no variants returns empty list, no fabricated variants', () async {
      final details = await productRepo.getProductDetails(
        zeroVariantProductId,
        businessId: targetBizId,
      );
      expect(details, isNotNull);
      final variants = details!['variants'] as List;
      // Truthful zero variants
      expect(variants, isEmpty);

      // Ensure local fallback store does not leak into authenticated details
      ProductRepository.addFallbackVariant(
        zeroVariantProductId,
        ProductVariant(
          id: 'fabricated_var_1',
          productId: zeroVariantProductId,
          sku: 'FAB-SKU-99',
          retailPriceCents: 1000,
          costPriceCents: 500,
          status: 'active',
        ),
      );
      final detailsAfterFallback = await productRepo.getProductDetails(
        zeroVariantProductId,
        businessId: targetBizId,
      );
      final variantsAfter = detailsAfterFallback!['variants'] as List;
      expect(variantsAfter, isEmpty, reason: 'Authenticated query must NEVER consult _localFallbackVariants');
    });

    test('Scenario B: Genuine tracked product with no inventory balances returns zero stock and empty locations', () async {
      final details = await productRepo.getProductDetails(
        zeroStockTrackedProductId,
        businessId: targetBizId,
      );
      expect(details, isNotNull);
      final prod = details!['product'] as Product;
      expect(prod.trackStockLevels, isTrue);

      final totalStock = details['totalStock'] as int;
      final locationBalances = details['locationBalances'] as List;
      expect(totalStock, equals(0));
      expect(locationBalances, isEmpty, reason: 'Must not fabricate synthetic locations or stock');
    });

    test('Scenario C: Untracked product preserves trackStockLevels = false', () async {
      final details = await productRepo.getProductDetails(
        zeroVariantProductId,
        businessId: targetBizId,
      );
      expect(details, isNotNull);
      final prod = details!['product'] as Product;
      expect(prod.trackStockLevels, isFalse, reason: 'Untracked products must truthfully indicate Tracking Disabled');
    });

    test('Scenario D: Genuine backend query failure rethrows truthful error without fallback mask', () async {
      // PostgrestException on invalid UUID syntax
      expect(
        () async => await productRepo.getProductDetails(
          "invalid-uuid-' OR 1=1 --",
          businessId: targetBizId,
        ),
        throwsA(anything),
        reason: 'Backend query errors must rethrow rather than returning fake fallback data',
      );
    });

    test('Scenario E: Business switch isolation prevents cross-tenant variant, image or stock leak', () async {
      // Lookup product under authorized business
      final details = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
      );
      expect(details!['variants'], isNotEmpty);

      // Lookup product under unauthorized / different business returns null or throws
      final otherDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: otherBizId,
      );
      expect(otherDetails, isNull, reason: 'RLS / business scoping must prevent cross-tenant lookup');
    });

    test('Scenario F: Location switch returns only genuine authorized location balances', () async {
      // Atelier query
      final atelierDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locAtelierId,
      );
      expect(atelierDetails!['totalStock'], equals(40));
      final atelierBalances = atelierDetails['locationBalances'] as List;
      expect(atelierBalances.length, equals(1));
      expect(atelierBalances.first['locationName'], equals('Flagship Atelier'));
      expect(atelierBalances.first['availableQty'], equals(40));

      // Depo query
      final depoDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locDepoId,
      );
      expect(depoDetails!['totalStock'], equals(142));
      final depoBalances = depoDetails['locationBalances'] as List;
      expect(depoBalances.length, equals(1));
      expect(depoBalances.first['locationName'], equals('Central Depo'));
      expect(depoBalances.first['availableQty'], equals(142));

      // All Locations query
      final allDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(allDetails!['totalStock'], equals(182));
    });

    test('Scenario G: Sign-out clears session and prevents private metadata from leaking', () async {
      await AuthService.instance.signOut();
      expect(client.auth.currentUser, isNull);

      // Offline query with no fallback data seeded returns empty
      ProductRepository.clearLocalState();
      final signedOutDetails = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
      );
      // When signed out and no fallback seeded, product is null
      expect(signedOutDetails, isNull, reason: 'Unauthenticated query without local fallback returns null, does not invent data');

      // Re-authenticate for clean teardown
      await AuthService.instance.signInWithPassword(
        email: authorizedOwnerEmail,
        password: authorizedOwnerPassword,
      );
    });

    test('Scenario H: Authoritative Silk Trench Coat reconciliation against PostgreSQL', () async {
      final details = await productRepo.getProductDetails(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(details, isNotNull);
      final prod = details!['product'] as Product;
      final variants = details['variants'] as List<ProductVariant>;

      expect(prod.id, equals(silkTrenchCoatId));
      expect(prod.name, equals('Silk Trench Coat'));
      expect(prod.businessId, equals(targetBizId));
      expect(prod.trackStockLevels, isFalse);

      expect(variants.length, equals(1));
      expect(variants.first.sku, equals('S6-TRENCH-SILK'));

      expect(details['totalStock'], equals(182));
      final balances = details['locationBalances'] as List;
      expect(balances.length, equals(2));
      final atelier = balances.firstWhere((b) => b['locationId'] == locAtelierId);
      final depo = balances.firstWhere((b) => b['locationId'] == locDepoId);
      expect(atelier['availableQty'], equals(40));
      expect(depo['availableQty'], equals(142));
    });
  });
}
