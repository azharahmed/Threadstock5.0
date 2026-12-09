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
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
  });

  setUp(() async {
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.adjust',
        'inventory.manage',
        'sales.view',
        'sales.create',
        'sales.refund',
        'purchasing.view',
        'purchasing.manage',
        'transfers.view',
        'transfers.manage',
        'customers.view',
        'customers.manage',
      },
    );
    CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
    CurrentBusinessService.instance.setSelectedLocation(null);
  });

  tearDown(() async {
    AuthorizationService.instance.clear();
  });

  group('CHECK 2 — REAL TRANSACTION-TO-DASHBOARD PERSISTENCE (ISOLATED SYNTHETIC BUSINESS)', () {
    late String synthBizId;
    late String synthLocA;
    late String synthLocB;
    late String synthProdId;
    late String synthVarId;
    late String synthSupplierId;
    late SupabaseClient client;

    setUpAll(() async {
      client = Supabase.instance.client;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final suffix = ts.toString().padLeft(12, '0').substring(0, 12);
      synthBizId = '22223333-4444-5555-6666-$suffix';
      synthLocA = '33334444-5555-6666-7777-$suffix';
      synthLocB = '44445555-6666-7777-8888-$suffix';
      synthProdId = '55556666-7777-8888-9999-$suffix';
      synthVarId = '66667777-8888-9999-0000-$suffix';
      synthSupplierId = '77778888-9999-0000-1111-$suffix';
      final synthUserId = AuthService.instance.currentUser!.id;

      // 1. Create fresh synthetic business
      await client.from('businesses').insert({
        'id': synthBizId,
        'owner_user_id': synthUserId,
        'legal_name': 'Isolated Persistence Boutique Ltd',
        'business_type': 'Boutique',
        'country_code': 'IN',
        'currency_code': 'INR',
        'location_range': '1',
      });

      // 2. Locations
      await client.from('locations').insert([
        {
          'id': synthLocA,
          'business_id': synthBizId,
          'name': 'Boutique Atelier Primary',
          'location_type': 'retail_store',
        },
        {
          'id': synthLocB,
          'business_id': synthBizId,
          'name': 'Warehouse Secondary',
          'location_type': 'warehouse',
        },
      ]);

      // 3. Supplier
      await client.from('suppliers').insert({
        'id': synthSupplierId,
        'business_id': synthBizId,
        'name': 'Synthetic Artisan Supplier',
        'status': 'active',
      });

      // 4. Product and Variant
      await client.from('products').insert({
        'id': synthProdId,
        'business_id': synthBizId,
        'name': 'Silk Crepe Blouse',
        'status': 'active',
      });

      await client.from('product_variants').insert({
        'id': synthVarId,
        'product_id': synthProdId,
        'sku': 'SCB-SYNTH-$suffix'.substring(0, 20),
        'retail_price_cents': 450000, // ₹4,500.00
        'cost_price_cents': 250000,
        'status': 'active',
      });

      // 5. Initial stock in Loc A and Loc B
      await InventoryRepository().adjustStock(
        businessId: synthBizId,
        locationId: synthLocA,
        variantId: synthVarId,
        quantityDelta: 20,
        reason: 'Initial test stock setup',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      await InventoryRepository().adjustStock(
        businessId: synthBizId,
        locationId: synthLocB,
        variantId: synthVarId,
        quantityDelta: 20,
        reason: 'Initial test stock setup warehouse',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
    });

    test('A. Customer Creation workflow updates totalCustomersCount in Dashboard', () async {
      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      final repo = DashboardRepository();
      final beforeData = await repo.fetchDashboardData(businessId: synthBizId);
      final initialCustomers = beforeData.totalCustomersCount;

      final ts = DateTime.now().millisecondsSinceEpoch;
      final newCustomer = await SalesRepository.instance.createCustomer(
        businessId: synthBizId,
        name: 'Synthetic Customer $ts',
        email: 'customer$ts@test.local',
        phone: '+9198765$ts'.substring(0, 13),
      );

      expect(newCustomer, isNotNull);
      expect(newCustomer!.id, isNotEmpty);

      final afterData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(afterData.totalCustomersCount, equals(initialCustomers + 1));
    });

    test('B. Completed Sale workflow updates todaySalesCents and completedSalesCount', () async {
      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      final repo = DashboardRepository();
      final beforeData = await repo.fetchDashboardData(businessId: synthBizId);
      final beforeSales = beforeData.todaySalesCents;
      final beforeOrders = beforeData.completedSalesCount;

      const salePriceMinor = 450000; // ₹4,500.00
      final result = await SalesRepository.instance.completeSale(
        businessId: synthBizId,
        locationId: synthLocA,
        customerId: null,
        subtotal: 4500.0,
        discount: 0.0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': synthProdId,
            'variant_id': synthVarId,
            'sku_snapshot': 'SCB-SYNTH',
            'product_name_snapshot': 'Silk Crepe Blouse',
            'quantity': 1,
            'unit_price_minor': salePriceMinor,
            'unit_cost_minor': 250000,
            'discount_minor': 0,
            'taxable_amount_minor': salePriceMinor,
            'tax_minor': 0,
            'line_total_minor': salePriceMinor,
          },
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': salePriceMinor,
            'processing_type': 'recorded',
          },
        ],
      );

      expect(result.success, isTrue, reason: result.errorMessage);
      expect(result.sale, isNotNull);
      expect(result.sale!.id, isNotEmpty);

      final afterData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(afterData.completedSalesCount, equals(beforeOrders + 1));
      expect(afterData.todaySalesCents, equals(beforeSales + salePriceMinor));
    });

    test('C. Purchase Order creation updates openPurchaseOrdersCount in Dashboard', () async {
      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      final repo = DashboardRepository();
      final beforeData = await repo.fetchDashboardData(businessId: synthBizId);
      final beforePOs = beforeData.openPurchaseOrdersCount;

      final res = await PurchasingRepository.instance.createPurchaseOrder(
        businessId: synthBizId,
        supplierId: synthSupplierId,
        destinationLocationId: synthLocA,
        status: 'ordered',
        notes: 'Stage 4 Reconciliation Synthetic PO',
        lines: [
          {
            'product_id': synthProdId,
            'variant_id': synthVarId,
            'quantity_ordered': 5,
            'unit_cost_minor': 250000,
          },
        ],
      );

      expect(res['success'], isTrue, reason: '${res['error']}');
      final afterData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(afterData.openPurchaseOrdersCount, equals(beforePOs + 1));
    });

    test('D. Stock Transfer creation updates pendingTransfersCount in Dashboard', () async {
      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      final repo = DashboardRepository();
      final beforeData = await repo.fetchDashboardData(businessId: synthBizId);
      final beforeTransfers = beforeData.pendingTransfersCount ?? 0;

      final res = await TransfersRepository.instance.createTransfer(
        businessId: synthBizId,
        sourceLocationId: synthLocA,
        destinationLocationId: synthLocB,
        status: 'in_transit',
        notes: 'Stage 4 Synthetic Transfer',
        lines: [
          {
            'variant_id': synthVarId,
            'product_name': 'Silk Crepe Blouse',
            'sku': 'SCB-SYNTH',
            'quantity': 1,
          },
        ],
      );

      expect(res['id'], isNotNull, reason: 'Expected created transfer to return non-null id: $res');
      final afterData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(afterData.pendingTransfersCount, greaterThanOrEqualTo(beforeTransfers + 1));
    });
  });

  group('CHECK 3 — FIRST-SALE ONBOARDING TRANSITION', () {
    test('Synthetic 0-sale business begins in Fresh Workspace and transitions permanently upon 1st sale', () async {
      final client = Supabase.instance.client;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final suffix = ts.toString().padLeft(12, '0').substring(0, 12);
      final synthBizId = '44444444-5555-6666-7777-$suffix';
      final synthLocId = '55555555-6666-7777-8888-$suffix';
      final synthUserId = AuthService.instance.currentUser!.id;

      // 1. Create fresh synthetic business
      await client.from('businesses').insert({
        'id': synthBizId,
        'owner_user_id': synthUserId,
        'legal_name': 'Zero Sales Boutique Ltd',
        'business_type': 'Boutique',
        'country_code': 'IN',
        'currency_code': 'INR',
        'location_range': '1',
      });

      // Insert location
      await client.from('locations').insert({
        'id': synthLocId,
        'business_id': synthBizId,
        'name': 'Boutique Atelier',
        'location_type': 'retail_store',
      });

      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(synthLocId);

      final repo = DashboardRepository();

      // Step 1: Initial state -> Fresh Workspace
      final initialData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(initialData.hasBusinessCompletedSale, isFalse, reason: 'Zero sales must have hasBusinessCompletedSale=false');
      expect(initialData.isFreshWorkspace, isTrue, reason: 'Business must start as Fresh Workspace');

      // Step 2: Add prerequisite product and variant
      final synthProdId = '66666666-7777-8888-9999-$suffix';
      final synthVarId = '77777777-8888-9999-0000-$suffix';
      await client.from('products').insert({
        'id': synthProdId,
        'business_id': synthBizId,
        'name': 'Silk Scarf',
        'status': 'active',
      });

      await client.from('product_variants').insert({
        'id': synthVarId,
        'product_id': synthProdId,
        'sku': 'SCARF-RED-$suffix'.substring(0, 20),
        'retail_price_cents': 100000, // ₹1,000.00
        'cost_price_cents': 40000,
        'status': 'active',
      });

      // Add initial stock via adjustStock domain service
      await InventoryRepository().adjustStock(
        businessId: synthBizId,
        locationId: synthLocId,
        variantId: synthVarId,
        quantityDelta: 10,
        reason: 'Initial onboarding stock reception',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      // Still fresh workspace before any completed sale
      final preSaleData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(preSaleData.hasBusinessCompletedSale, isFalse);
      expect(preSaleData.isFreshWorkspace, isTrue);

      // Step 3: Complete its first legitimate sale
      final saleRes = await SalesRepository.instance.completeSale(
        businessId: synthBizId,
        locationId: synthLocId,
        customerId: null,
        subtotal: 1000.0,
        discount: 0.0,
        tax: 0.0,
        total: 1000.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': synthProdId,
            'variant_id': synthVarId,
            'sku_snapshot': 'SCARF-RED',
            'product_name_snapshot': 'Silk Scarf',
            'quantity': 1,
            'unit_price_minor': 100000,
            'unit_cost_minor': 40000,
            'discount_minor': 0,
            'taxable_amount_minor': 100000,
            'tax_minor': 0,
            'line_total_minor': 100000,
          },
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 100000,
            'processing_type': 'recorded',
          },
        ],
      );

      expect(saleRes.success, isTrue, reason: saleRes.errorMessage);
      expect(saleRes.sale, isNotNull);
      final firstSaleId = saleRes.sale!.id;

      // Step 4: Authoritatively verify PostgreSQL status
      final dbSale = await client
          .from('sales')
          .select('id, status, total_minor')
          .eq('id', firstSaleId)
          .single();
      expect(dbSale['status'], equals('completed'));
      expect(dbSale['total_minor'], equals(100000));

      // Step 5: Dashboard permanently transitions out of Fresh Workspace
      final matureData = await repo.fetchDashboardData(businessId: synthBizId);
      expect(matureData.hasBusinessCompletedSale, isTrue, reason: 'Lifetime sale completed');
      expect(matureData.isFreshWorkspace, isFalse, reason: 'Dashboard transitioned to mature');
      expect(matureData.todaySalesCents, equals(100000));
      expect(matureData.completedSalesCount, equals(1));

      // Step 6: Location/Period with zero sales does NOT re-trigger Fresh Workspace
      final emptyLocationId = '88888888-9999-0000-1111-$suffix';
      await client.from('locations').insert({
        'id': emptyLocationId,
        'business_id': synthBizId,
        'name': 'Second Unused Location',
        'location_type': 'warehouse',
      });

      CurrentBusinessService.instance.setSelectedLocation(emptyLocationId);
      final secondLocData = await repo.fetchDashboardData(businessId: synthBizId);

      // Crucial verification: Even though this location has 0 sales, isFreshWorkspace is FALSE!
      expect(secondLocData.todaySalesCents, equals(0), reason: 'Zero sales at second location');
      expect(secondLocData.completedSalesCount, equals(0));
      expect(secondLocData.hasBusinessCompletedSale, isTrue, reason: 'Business has completed a lifetime sale');
      expect(secondLocData.isFreshWorkspace, isFalse, reason: 'Onboarding never returns for mature business');
    });
  });

  group('CHECK 5 — LOCAL PREFERENCES SAFETY CONTRACT', () {
    test('Preferences layout is strictly partitioned by businessId + userId without cloud sync', () async {
      final prefService = AppPreferencesService.instance;
      const bizA = 'biz-alpha-uuid';
      const bizB = 'biz-beta-uuid';
      const userAlice = 'user-alice-uuid';
      const userBob = 'user-bob-uuid';

      // Alice sets layout on Biz A
      final layoutAlice = [
        {'type': 'netSales', 'visible': true, 'colSpan': 1, 'order': 0},
      ];
      await prefService.setDashboardLayout(bizA, layoutAlice, userId: userAlice);

      // Verify layout retrieved for Alice in Biz A
      final storedAliceA = prefService.getDashboardLayout(bizA, userId: userAlice);
      expect(storedAliceA, isNotNull);
      expect(storedAliceA!.length, equals(1));

      // Bob in Biz A has null
      expect(prefService.getDashboardLayout(bizA, userId: userBob), isNull);

      // Alice in Biz B has null
      expect(prefService.getDashboardLayout(bizB, userId: userAlice), isNull);

      // Clean up
      await prefService.clearDashboardLayout(bizA, userId: userAlice);
      expect(prefService.getDashboardLayout(bizA, userId: userAlice), isNull);
    });
  });
}
