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
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';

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
  const pilotBizId = '11111111-1111-1111-1111-111111111111';
  const competitorBizId = '99999999-9999-9999-9999-999999999999';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  const silkTrenchCoatId = 'cccc9999-dddd-eeee-ffff-179198600006';
  const capeProductId = '831a8f9a-dfd4-4965-8246-cf10eefc3f97';
  const tailoringConsultationId = 'a392df48-785c-4f74-9347-82e8f1324bb1';

  late SupabaseClient client;
  final inventoryRepo = InventoryRepository();
  final ageingRepo = StockAgeingRepository();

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

  group('INVENTORY & STOCK REPORTS — STAGE 1: REAL DATA VERIFICATION', () {
    test('1. Authoritative Inventory Balances: Silk Trench Coat location breakdown and aggregation', () async {
      // Atelier
      final atelierSummary = await inventoryRepo.getProductInventorySummary(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locAtelierId,
      );
      expect(atelierSummary, isNotNull);
      expect(atelierSummary!.availableQty, equals(40));

      // Central Depo
      final depoSummary = await inventoryRepo.getProductInventorySummary(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: locDepoId,
      );
      expect(depoSummary, isNotNull);
      expect(depoSummary!.availableQty, equals(142));

      // All Locations aggregation
      final allSummary = await inventoryRepo.getProductInventorySummary(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(allSummary, isNotNull);
      expect(allSummary!.availableQty, equals(182));
      expect(allSummary.availableQty, equals(atelierSummary.availableQty + depoSummary.availableQty));
    });

    test('2. Product Contract: Untracked product with existing balances displays Tracking Disabled', () async {
      final summary = await inventoryRepo.getProductInventorySummary(
        silkTrenchCoatId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(summary, isNotNull);
      expect(summary!.trackStockLevels, isFalse);
      expect(summary.stockStatus, equals(StockStatus.trackingDisabled));
      expect(summary.stockStatusLabel, equals('Tracking Disabled'));
      // Physical units remain truthfully recorded (182) without triggering low-stock alert
      expect(summary.availableQty, equals(182));
    });

    test('3. Tracked Product with positive stock: Stage2 Tracked Cashmere Cape', () async {
      final summary = await inventoryRepo.getProductInventorySummary(
        capeProductId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(summary, isNotNull);
      expect(summary!.trackStockLevels, isTrue);
      expect(summary.availableQty, equals(25));
      expect(summary.stockStatus, equals(StockStatus.inStock));
      expect(summary.stockStatusLabel, equals('In Stock'));
    });

    test('4. Tracked Product without inventory balance rows: Stage2 Bespoke Tailoring Consultation', () async {
      final summary = await inventoryRepo.getProductInventorySummary(
        tailoringConsultationId,
        businessId: targetBizId,
        locationId: 'all',
      );
      expect(summary, isNotNull);
      expect(summary!.trackStockLevels, isTrue);
      expect(summary.availableQty, equals(0));
      expect(summary.stockStatus, equals(StockStatus.outOfStock));
      expect(summary.stockStatusLabel, equals('Out of Stock'));
    });

    test('5. Immutable Stock Ledger Reconciliation: Deltas equal balance for Silk Trench Coat', () async {
      final variantRows = await client
          .from('product_variants')
          .select('id')
          .eq('product_id', silkTrenchCoatId);
      expect((variantRows as List), isNotEmpty);
      final variantId = variantRows.first['id'] as String;

      // Query ledger directly from PostgreSQL
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('location_id, quantity_delta, event_type')
          .eq('variant_id', variantId)
          .eq('business_id', targetBizId);

      int atelierDelta = 0;
      int depoDelta = 0;
      for (final row in (ledgerRows as List)) {
        final loc = row['location_id'] as String;
        final delta = (row['quantity_delta'] as num).toInt();
        if (loc == locAtelierId) {
          atelierDelta += delta;
        } else if (loc == locDepoId) {
          depoDelta += delta;
        }
      }

      expect(atelierDelta, equals(40), reason: 'Flagship Atelier ledger deltas must sum to 40');
      expect(depoDelta, equals(142), reason: 'Central Depo ledger deltas must sum to 142');
      expect(atelierDelta + depoDelta, equals(182));
    });

    test('6. Shared Pilot Business Ledger Read-Only Preservation: Exactly 47 historical rows', () async {
      final countRes = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      final count = (countRes as List).length;
      expect(count, equals(47), reason: 'Pilot business ledger must remain intact at 47 rows');
    });

    test('7. Cross-Tenant Isolation: Competitor tenant returns zero inventory without data leak', () async {
      final summaries = await inventoryRepo.getProductInventorySummaries(
        businessId: competitorBizId,
        locationId: 'all',
      );
      expect(summaries, isEmpty, reason: 'Rival business must return empty without leaking records');

      final balances = await client
          .from('inventory_balances')
          .select()
          .eq('business_id', competitorBizId);
      expect((balances as List), isEmpty, reason: 'RLS must block access to other tenant balances');
    });

    test('8. Cross-Location Stock Breakdown matches individual balances', () async {
      final crossLocStock = await inventoryRepo.getCrossLocationStock(
        businessId: targetBizId,
        productId: silkTrenchCoatId,
      );
      expect(crossLocStock, isNotEmpty);
      expect(crossLocStock.containsKey(silkTrenchCoatId), isTrue);

      final breakdown = crossLocStock[silkTrenchCoatId]!;
      expect(breakdown[locAtelierId], equals(40));
      expect(breakdown[locDepoId], equals(142));
    });

    test('9. Stock Ageing Report Live Query: Genuine products, values, and age calculation', () async {
      final ageingSummary = await ageingRepo.loadStockAgeing();
      expect(ageingSummary.isEmpty, isFalse);
      expect(ageingSummary.totalUnits, greaterThan(0));
      expect(ageingSummary.totalValue, greaterThan(0));
      expect(ageingSummary.items, isNotEmpty);

      // Verify Silk Trench Coat is included with genuine metrics
      final trenchItem = ageingSummary.items.firstWhere(
        (i) => i.productId == silkTrenchCoatId,
        orElse: () => throw StateError('Silk Trench Coat must be present in stock ageing'),
      );
      expect(trenchItem.qty, greaterThanOrEqualTo(40));
      expect(trenchItem.numericValue, greaterThan(0));
      expect(trenchItem.riskLevel, isNotNull);
    });

    test('10. Damaged Balances Query: Truthfully returns damaged balances with positive quantity', () async {
      final damaged = await inventoryRepo.getDamagedBalances(
        businessId: targetBizId,
      );
      expect(damaged, isA<List<Map<String, dynamic>>>());
      for (final rec in damaged) {
        expect(rec['damaged_qty'], greaterThan(0));
      }
    });
  });
}
