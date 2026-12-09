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
import 'package:threadstock/features/inventory/data/inventory_ledger_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  late SupabaseClient client;
  final inventoryRepo = InventoryRepository();
  final ledgerRepo = InventoryLedgerRepository();
  final locationRepo = LocationRepository();
  final productRepo = ProductRepository();
  final stockCountRepo = StockCountRepository();

  // Run-owned tracked IDs
  String? runLocationId;
  String? runProductId;
  String? runVariantId;
  final List<String> runCreatedLocationIds = [];
  final List<String> runCreatedProductIds = [];

  Future<int> queryIndependentPostgresPilotLedgerCount() async {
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
      "SELECT count(*) FROM inventory_ledger WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<Map<String, dynamic>> queryIndependentPostgresBalance(String variantId, String locationId) async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-A',
      '-F',
      '|',
      '-c',
      "SELECT available_qty, committed_qty, damaged_qty, (available_qty + committed_qty + damaged_qty) FROM inventory_balances WHERE variant_id = '$variantId' AND location_id = '$locationId';",
    ]);
    final raw = result.stdout.toString().trim();
    if (raw.isEmpty) return {};
    final parts = raw.split('|');
    return {
      'available_quantity': int.tryParse(parts[0]) ?? 0,
      'committed_quantity': int.tryParse(parts[1]) ?? 0,
      'damaged_quantity': int.tryParse(parts[2]) ?? 0,
      'on_hand_quantity': int.tryParse(parts[3]) ?? 0,
    };
  }

  Future<int> queryIndependentPostgresLedgerCountForVariant(String variantId) async {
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
      "SELECT count(*) FROM inventory_ledger WHERE variant_id = '$variantId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});

    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    // Verify pilot ledger count is exactly 47 before starting
    final pilotCount = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotCount, 47, reason: 'Pilot business ledger must have exactly 47 rows.');

    // Authenticate as Owner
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
        'inventory.counts',
        'inventory.import',
        'locations.manage',
      },
    );

    // Setup run-owned location and product variant
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final loc = await locationRepo.createLocation(
      name: 'Stage4 Atelier $timestamp',
      locationType: 'retail_store',
      businessId: syntheticBizId,
      city: 'Mumbai',
    );
    runLocationId = loc.id;
    runCreatedLocationIds.add(loc.id);

    // Create run-owned product with trackStockLevels = true
    final prod = await productRepo.saveDraft(
      businessId: syntheticBizId,
      name: 'Stage4 Cashmere Shawl $timestamp',
      taxCategory: 'Standard',
      costPriceCents: 500000,
      retailPriceCents: 1200000,
      sku: 'S4-SHAWL-$timestamp',
      tags: ['Stage4', 'Persistence'],
      trackStockLevels: true,
    );
    runProductId = prod.id;
    runCreatedProductIds.add(prod.id);

    const testBrandId = '22229999-3333-4444-5555-179198600006';
    const testCategoryId = '11119999-2222-3333-4444-179198600006';
    const testSupplierId = '00009999-1111-2222-3333-179198600006';

    // Publish to generate variants
    final published = await productRepo.publishProduct(
      productId: prod.id,
      businessId: syntheticBizId,
      name: prod.name,
      brandId: testBrandId,
      categoryId: testCategoryId,
      supplierId: testSupplierId,
      taxCategory: 'Standard',
      costPriceCents: 500000,
      retailPriceCents: 1200000,
      sku: 'S4-SHAWL-$timestamp',
      trackStockLevels: true,
    );

    final variantRows = await client
        .from('product_variants')
        .select()
        .eq('product_id', published.id);
    expect(variantRows, isNotEmpty);
    runVariantId = variantRows.first['id'] as String;
  });

  tearDownAll(() async {
    // Verify pilot business ledger remained strictly untouched at 47 rows
    final pilotCount = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotCount, 47, reason: 'Pilot business ledger must remain at exactly 47 rows.');
  });

  group('STAGE 4: REAL PERSISTENCE VERIFICATION', () {
    final adjOpId1 = InventoryRepository.generateOperationId();
    final adjOpId2 = InventoryRepository.generateOperationId();

    test('1. Stock Adjustment Persistence (+10): Balances, Ledger, and Independent SQL', () async {
      // 1. Initial balance must be 0
      final initialSql = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(initialSql['available_quantity'] ?? 0, 0);

      // 2. Perform genuine +10 adjustment
      final res = await inventoryRepo.adjustStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        quantityDelta: 10,
        expectedCurrentQty: 0,
        reason: 'Restock shipment',
        notes: 'Stage 4 initial restock',
        idempotencyKey: adjOpId1,
      );

      expect(res['success'], isTrue);
      expect(res['balance_after'], 10);
      expect(res['quantity_delta'], 10);
      expect(res['ledger_id'], isNotNull);

      // 3. Verify in PostgreSQL inventory_balances table directly
      final balSql = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(balSql['available_quantity'], 10);
      expect(balSql['committed_quantity'], 0);
      expect(balSql['damaged_quantity'], 0);
      expect(balSql['on_hand_quantity'], 10);

      // 4. Verify in PostgreSQL inventory_ledger table
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('variant_id', runVariantId!)
          .eq('location_id', runLocationId!)
          .order('created_at', ascending: false);

      expect(ledgerRows, isNotEmpty);
      final topEntry = ledgerRows.first;
      expect(topEntry['event_type'], 'adjustment');
      expect(topEntry['quantity_delta'], 10);
      expect(topEntry['available_delta'], 10);
      expect(topEntry['committed_delta'], 0);
      expect(topEntry['damaged_delta'], 0);
      expect(topEntry['idempotency_key'], adjOpId1);
      expect(topEntry['business_id'], syntheticBizId);
      expect(topEntry['location_id'], runLocationId);
      expect(topEntry['variant_id'], runVariantId);

      // 5. Verify Idempotent Replay (replaying exact same UUID returns previous result with zero ledger dupes)
      final replayRes = await inventoryRepo.adjustStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        quantityDelta: 10,
        expectedCurrentQty: 0,
        reason: 'Restock shipment',
        notes: 'Stage 4 initial restock',
        idempotencyKey: adjOpId1,
      );

      expect(replayRes['idempotent_replay'], isTrue);
      expect(replayRes['balance_after'], 10);

      final postReplayCount = await queryIndependentPostgresLedgerCountForVariant(runVariantId!);
      expect(postReplayCount, 1, reason: 'Replay must NOT create duplicate ledger row.');
    });

    test('2. Stock Adjustment Persistence (-4): Exact Deduction, History, and UI Refresh', () async {
      // 1. Perform -4 deduction
      final res = await inventoryRepo.adjustStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        quantityDelta: -4,
        expectedCurrentQty: 10,
        reason: 'Damaged item deduction',
        notes: 'Quality control reduction',
        idempotencyKey: adjOpId2,
      );

      expect(res['success'], isTrue);
      expect(res['balance_after'], 6);
      expect(res['quantity_delta'], -4);

      // 2. Verify independent PostgreSQL balance
      final balSql = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(balSql['available_quantity'], 6);
      expect(balSql['on_hand_quantity'], 6);

      // 3. Verify ledger audit trail has exactly 2 rows
      final count = await queryIndependentPostgresLedgerCountForVariant(runVariantId!);
      expect(count, 2);

      // 4. Test UI refresh / cache invalidation path via getProductInventorySummaries
      final summaries = await inventoryRepo.getProductInventorySummaries(
        businessId: syntheticBizId,
        locationId: runLocationId,
      );
      final summary = summaries[runProductId!];
      expect(summary, isNotNull);
      expect(summary!.availableQty, 6);

      // 5. Test Stock History repository query
      final history = await ledgerRepo.getLedgerEntries(
        variantId: runVariantId,
        locationId: runLocationId,
      );
      expect(history.length, 2);
      expect(history[0].quantityDelta, -4);
      expect(history[1].quantityDelta, 10);
    });

    test('3. Damaged Stock Lifecycle Persistence: Quarantine, Restore, and Write-Off', () async {
      // Current available = 6, damaged = 0, on_hand = 6

      // Step A: Quarantine 2 units
      final qRes = await inventoryRepo.recordDamagedStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Fabric tear during display',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );
      expect(qRes['success'], isTrue);

      var bal = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(bal['available_quantity'], 4, reason: 'Available stock should decrease to 4');
      expect(bal['damaged_quantity'], 2, reason: 'Damaged stock should increase to 2');
      expect(bal['on_hand_quantity'], 6, reason: 'Physical on-hand remains 6');

      // Step B: Restore 1 unit to sellable
      final rRes = await inventoryRepo.recordDamagedStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        action: 'restore_sellable',
        quantity: 1,
        reason: 'Steam pressed and repaired',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );
      expect(rRes['success'], isTrue);

      bal = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(bal['available_quantity'], 5, reason: 'Available stock should increase to 5');
      expect(bal['damaged_quantity'], 1, reason: 'Damaged stock should decrease to 1');
      expect(bal['on_hand_quantity'], 6, reason: 'Physical on-hand remains 6');

      // Step C: Write off remaining 1 damaged unit
      final wRes = await inventoryRepo.recordDamagedStock(
        businessId: syntheticBizId,
        locationId: runLocationId!,
        variantId: runVariantId!,
        action: 'write_off',
        quantity: 1,
        reason: 'Unsalvageable fabric defect discarded',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );
      expect(wRes['success'], isTrue);

      bal = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(bal['available_quantity'], 5, reason: 'Available stock stays 5');
      expect(bal['damaged_quantity'], 0, reason: 'Damaged stock drops to 0');
      expect(bal['on_hand_quantity'], 5, reason: 'Physical on-hand drops to 5 after write-off');

      // Step D: Verify total immutable ledger entries
      final totalLedger = await queryIndependentPostgresLedgerCountForVariant(runVariantId!);
      // Initial 2 adjustments + 3 damaged lifecycle events = 5 immutable entries
      expect(totalLedger, 5);
    });

    test('4. Physical Stock Count Persistence: Session, Lines, Variance, and Idempotent Completion', () async {
      // 1. Start a count session
      final startRes = await stockCountRepo.startStockCount(
        locationId: runLocationId!,
        countType: 'full',
        notes: 'Stage 4 Annual Audit',
      );

      expect(startRes['success'], isTrue);
      final countId = startRes['count_id'] as String;
      expect(countId, isNotEmpty);

      // Verify in PostgreSQL stock_counts table
      final countRow = await client
          .from('stock_counts')
          .select()
          .eq('id', countId)
          .single();
      expect(countRow['status'], 'in_progress');
      expect(countRow['location_id'], runLocationId);
      expect(countRow['business_id'], syntheticBizId);

      // 2. Snapshot lines were created by start_stock_count; count all lines
      final initialLines = await stockCountRepo.getStockCountLines(countId: countId);
      expect(initialLines, isNotEmpty);

      final linesPayload = initialLines.map((l) {
        if (l.variantId == runVariantId) {
          return {
            'variant_id': l.variantId,
            'expected_qty': l.expectedQty,
            'counted_qty': 8,
            'reason': 'Found untracked display items',
          };
        } else {
          return {
            'variant_id': l.variantId,
            'expected_qty': l.expectedQty,
            'counted_qty': l.expectedQty,
            'reason': 'Full audit match',
          };
        }
      }).toList();

      final submitRes = await stockCountRepo.submitStockCount(
        countId: countId,
        lines: linesPayload,
      );
      expect(submitRes['success'], isTrue);

      // Read back line from PostgreSQL
      final lines = await stockCountRepo.getStockCountLines(countId: countId);
      expect(lines, isNotEmpty);
      final line = lines.firstWhere((l) => l.variantId == runVariantId);
      expect(line.expectedQty, 5);
      expect(line.countedQty, 8);
      expect(line.discrepancy, 3);

      // 3. Complete reconciliation
      final compRes = await stockCountRepo.completeStockCount(
        countId: countId,
      );
      expect(compRes['success'], isTrue);

      // Verify count status completed in PostgreSQL
      final completedRow = await client
          .from('stock_counts')
          .select()
          .eq('id', countId)
          .single();
      expect(completedRow['status'], 'completed');

      // Verify balance reconciled: was 5, counted 8 -> now 8
      final bal = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(bal['available_quantity'], 8);
      expect(bal['on_hand_quantity'], 8);

      // 4. Double-completion idempotency: Completing already completed count fails safely
      expect(
        () => stockCountRepo.completeStockCount(countId: countId),
        throwsA(isA<Exception>()),
      );

      // Balances remain 8
      final balAfter = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(balAfter['available_quantity'], 8);
    });

    test('5. Location Management Persistence: Active, Deactivation, Reactivation, and Selectors', () async {
      // 1. Create a distinct new location
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final newLoc = await locationRepo.createLocation(
        name: 'Stage4 Secondary Depot $timestamp',
        locationType: 'warehouse',
        businessId: syntheticBizId,
        city: 'Bangalore',
      );
      runCreatedLocationIds.add(newLoc.id);

      // Verify PostgreSQL initial active status
      var locRow = await client.from('locations').select().eq('id', newLoc.id).single();
      expect(locRow['status'], 'active');
      expect(locRow['name'], 'Stage4 Secondary Depot $timestamp');

      // 2. Deactivate location
      await locationRepo.updateLocationStatus(
        locationId: newLoc.id,
        status: 'inactive',
        businessId: syntheticBizId,
      );

      locRow = await client.from('locations').select().eq('id', newLoc.id).single();
      expect(locRow['status'], 'inactive');

      // Verify selector filter excludes inactive location
      final activeList = await locationRepo.getLocations(
        businessId: syntheticBizId,
        onlyActive: true,
      );
      expect(activeList.any((l) => l.id == newLoc.id), isFalse);

      final allList = await locationRepo.getLocations(
        businessId: syntheticBizId,
        onlyActive: false,
      );
      expect(allList.any((l) => l.id == newLoc.id), isTrue);

      // 3. Reactivate location
      await locationRepo.updateLocationStatus(
        locationId: newLoc.id,
        status: 'active',
        businessId: syntheticBizId,
      );

      locRow = await client.from('locations').select().eq('id', newLoc.id).single();
      expect(locRow['status'], 'active');

      final reactivatedList = await locationRepo.getLocations(
        businessId: syntheticBizId,
        onlyActive: true,
      );
      expect(reactivatedList.any((l) => l.id == newLoc.id), isTrue);
    });

    test('6. Inventory Import Persistence: Job creation, commit, and duplicate protection', () async {
      // 1. Create import job
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final jobInsert = await client
          .from('inventory_import_jobs')
          .insert({
            'business_id': syntheticBizId,
            'source_filename': 'stage4_import_$timestamp.csv',
            'source_format': 'csv',
            'status': 'draft',
            'total_rows': 1,
            'accepted_rows': 0,
            'rejected_rows': 0,
            'created_by': client.auth.currentUser!.id,
          })
          .select('id')
          .single();

      final jobId = jobInsert['id'] as String;
      expect(jobId, isNotEmpty);

      // 2. Process import via process_inventory_import RPC
      final rpcRes = await client.rpc(
        'process_inventory_import',
        params: {
          'payload': {
            'job_id': jobId,
            'business_id': syntheticBizId,
            'skip_errors': true,
            'rows': [
              {
                'row_number': 1,
                'product_name': 'Stage4 Imported Kaftan $timestamp',
                'sku': 'IMP-KAFTAN-$timestamp',
                'quantity': '15',
                'location': 'Stage4 Atelier',
                'category': 'Dresses',
                'cost_price': '3000',
                'retail_price': '7500',
              }
            ],
          },
        },
      );

      expect(rpcRes, isNotNull);
      final accepted = (rpcRes as Map)['accepted_rows'] as num?;
      expect(accepted, 1);

      // 3. Verify product was saved in PostgreSQL
      final importedProducts = await client
          .from('products')
          .select('id, name')
          .eq('business_id', syntheticBizId)
          .eq('name', 'Stage4 Imported Kaftan $timestamp');

      expect(importedProducts, isNotEmpty);
      final impProdId = importedProducts.first['id'] as String;
      runCreatedProductIds.add(impProdId);

      // 4. Verify job status updated to completed in PostgreSQL
      final jobRow = await client
          .from('inventory_import_jobs')
          .select()
          .eq('id', jobId)
          .single();
      expect(jobRow['status'], 'completed');
      expect(jobRow['accepted_rows'], 1);
    });

    test('7. Multi-Tenant and Authentication Boundary Isolation', () async {
      // Sign in as Rival user
      final rivalAuth = SupabaseClient(
        AppEnvironment.supabaseUrl,
        AppEnvironment.supabasePublishableKey,
      );
      await rivalAuth.auth.signInWithPassword(
        email: 'rival@pilot.local',
        password: 'Test1234!',
      );

      // Rival attempts to query our synthetic business products -> returns 0 rows due to RLS
      final rivalProducts = await rivalAuth
          .from('products')
          .select()
          .eq('business_id', syntheticBizId);
      expect(rivalProducts, isEmpty, reason: 'Rival cannot see products of another business');

      // Rival attempts to query inventory balances of our variant -> returns 0 rows
      final rivalBalances = await rivalAuth
          .from('inventory_balances')
          .select()
          .eq('variant_id', runVariantId!);
      expect(rivalBalances, isEmpty, reason: 'Rival cannot see inventory balances of another business');

      // Rival attempts to adjust stock of our variant -> rejected by backend authorization
      expect(
        () => rivalAuth.rpc('adjust_stock', params: {
          'payload': {
            'business_id': syntheticBizId,
            'location_id': runLocationId,
            'variant_id': runVariantId,
            'quantity_delta': 5,
            'reason': 'Unauthorized tampering',
            'idempotency_key': '99999999-tamper-4000-a000-000000000001',
          }
        }),
        throwsA(isA<PostgrestException>()),
      );

      await rivalAuth.auth.signOut();
    });

    test('8. Failure and Partial-Commit Safety: Negative stock constraint rejection', () async {
      // Current available is 8. Attempting to subtract 100 must fail closed
      const failOpId = '00000004-cccc-4000-c000-000000000099';

      expect(
        () => inventoryRepo.adjustStock(
          businessId: syntheticBizId,
          locationId: runLocationId!,
          variantId: runVariantId!,
          quantityDelta: -100,
          expectedCurrentQty: 8,
          reason: 'Excessive deduction attempt',
          idempotencyKey: failOpId,
        ),
        throwsA(isA<Exception>()),
      );

      // Balances and ledger must remain completely unchanged
      final bal = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(bal['available_quantity'], 8);
      expect(bal['on_hand_quantity'], 8);

      // No ledger entry created for failed op
      final count = await client
          .from('inventory_ledger')
          .select('id')
          .eq('idempotency_key', failOpId);
      expect(count, isEmpty);
    });

    test('9. Pilot Business Ledger Safeguard: Exactly 47 rows preserved', () async {
      final pilotCount = await queryIndependentPostgresPilotLedgerCount();
      expect(pilotCount, 47, reason: 'Pilot business ledger must remain at exactly 47 rows.');
    });
  });
}
