@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback = (cert, host, port) => true;
    client.idleTimeout = Duration.zero;
    return client;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';

  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  const brandId = '22229999-3333-4444-5555-179198600006';
  const categoryId = '11119999-2222-3333-4444-179198600006';
  const supplierId = '00009999-1111-2222-3333-179198600006';

  late SupabaseClient client;
  final inventoryRepo = InventoryRepository();
  final locationRepo = LocationRepository();
  final stockCountRepo = StockCountRepository();
  final productRepo = ProductRepository();

  final runTimestamp = DateTime.now().millisecondsSinceEpoch;
  late Product runOwnedProduct;
  late ProductVariant runOwnedVariant;
  late StockLocation runOwnedLocation;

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
    await Future.delayed(const Duration(seconds: 4));

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
    CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    // Create run-owned product with 50 units opening stock
    runOwnedProduct = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Closeout Test Tunic $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 2500,
      retailPriceCents: 7500,
      sku: 'SKU-CO-TUNIC-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 50,
    );
    final variants = await productRepo.getProductVariants(runOwnedProduct.id);
    runOwnedVariant = variants.first;

    // Create run-owned location
    runOwnedLocation = await locationRepo.createLocation(
      name: 'Closeout Annex $runTimestamp',
      locationType: 'retail_store',
      businessId: targetBizId,
      city: 'Delhi',
    );
  });

  tearDownAll(() async {
    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('CHECK 1 — STOCK ADJUSTMENT IDEMPOTENCY, RETRIES & CONCURRENCY', () {
    test('A. Adjustment +10 commits and response is received', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(before['available'], equals(50));

      final opIdA = InventoryRepository.generateOperationId();
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 50,
        reason: 'Restock batch A',
        idempotencyKey: opIdA,
      );

      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(60));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(60));

      // 1 ledger event created
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('location_id', locAtelierId)
          .eq('event_type', 'adjustment');
      expect(ledgerRows.length, equals(1));
    });

    test('B & C. Adjustment +10 commits, response lost, client retries without changing intended identity', () async {
      // Current available is 60.
      // Logical operation receives stable operation UUID prior to first submission
      final opIdB = InventoryRepository.generateOperationId();
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 60,
        reason: 'Restock batch B',
        idempotencyKey: opIdB,
      );
      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(70));

      // Client simulates network disconnect where the response was lost.
      // Client retries with the SAME stable operation UUID:
      final retryRes = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 60, // Snapshot was captured before uncertain outcome
        reason: 'Restock batch B',
        idempotencyKey: opIdB,
      );
      // Migration 064 returns idempotent replay without double-mutating stock
      expect(retryRes['success'], isTrue);
      expect(retryRes['idempotent_replay'], isTrue);
      expect(retryRes['operation_posted_qty'], equals(70));

      // In contrast, attempting a retry with a NEW operation UUID using the stale snapshot (60) is rejected
      bool staleNewOpRejected = false;
      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: 10,
          expectedCurrentQty: 60, // Stale snapshot with DIFFERENT operation identity
          reason: 'Uncoordinated retry attempt',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ).timeout(const Duration(seconds: 4));
      } catch (e) {
        staleNewOpRejected = true;
      }
      expect(staleNewOpRejected, isTrue);

      // Verify NO duplicate adjustment was posted; balance remains exactly 70
      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(70));

      // Only 2 adjustments total exist for this variant at Atelier (Batch A and Batch B)
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('location_id', locAtelierId)
          .eq('event_type', 'adjustment');
      expect(ledgerRows.length, equals(2));
    });

    test('D. Client retries after refreshing current available stock (blind retry vulnerability)', () async {
      // Demonstrates that if client re-fetches current stock (now 70) and re-submits +10:
      // With a new unique idempotency key, the server treats it as another legitimate adjustment.
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 70, // refreshed
        reason: 'Blind retry after refresh',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(80));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(80));
    });

    test('E. Two independent legitimate +10 adjustments are submitted', () async {
      // 80 -> 90
      final res1 = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 80,
        reason: 'Legitimate independent shipment 1',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      expect(res1['success'], isTrue);
      expect(res1['new_qty'], equals(90));

      // 90 -> 100
      final res2 = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 90,
        reason: 'Legitimate independent shipment 2',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      expect(res2['success'], isTrue);
      expect(res2['new_qty'], equals(100));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(100));
    });

    test('F. Two simultaneous sessions attempt adjustments with the same expected quantity', () async {
      // Current available is 100. Both sessions submit delta +5 with expectedCurrentQty = 100.
      final future1 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 100,
        reason: 'Session 1 adjustment',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      final future2 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 100,
        reason: 'Session 2 adjustment',
        idempotencyKey: InventoryRepository.generateOperationId(),
      ).timeout(const Duration(seconds: 4));

      // One must succeed, the other must fail / timeout due to concurrency conflict (row-level lock)
      int successCount = 0;
      int conflictCount = 0;

      try {
        final r1 = await future1;
        if (r1['success'] == true) successCount++;
      } catch (e) {
        conflictCount++;
      }

      try {
        final r2 = await future2;
        if (r2['success'] == true) successCount++;
      } catch (e) {
        conflictCount++;
      }

      expect(successCount, equals(1));
      expect(conflictCount, equals(1));

      // Final balance is exactly 105 (not 110)
      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(105));
    });

    test('G. Backend rejects an adjustment before committing (e.g. negative stock)', () async {
      // Attempt to deduct 500 units from balance of 105
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: -500,
          expectedCurrentQty: 105,
          reason: 'Excess deduction test',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          equals('22003'),
        )),
      );

      // Verify balance is completely untouched
      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(105));
    });

    test('H. Stale expected quantity produces a definitive conflict without data change', () async {
      bool conflictCaught = false;
      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: 10,
          expectedCurrentQty: 25, // actual is 105
          reason: 'Stale snapshot adjustment',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ).timeout(const Duration(seconds: 4));
      } catch (e) {
        conflictCaught = true;
      }
      expect(conflictCaught, isTrue);

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(105));
    });

    test('J. Context changes during pending operation are location-scoped', () async {
      // Adjusting Depo location does not change Atelier balance
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locDepoId,
        variantId: runOwnedVariant.id,
        quantityDelta: 15,
        reason: 'Warehouse restock',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      expect(res['success'], isTrue);

      final balAtelier = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAtelier['available'], equals(105));

      final balDepo = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locDepoId,
        businessId: targetBizId,
      );
      expect(balDepo['available'], equals(15));
    });
  });

  group('CHECK 2 — STOCK COUNT BALANCE RECONCILIATION VERIFICATION', () {
    test('Stock count reconciles from actual snapshot without touching unrelated locations', () async {
      // 1. Populate initial stock at runOwnedLocation
      await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runOwnedLocation.id,
        variantId: runOwnedVariant.id,
        quantityDelta: 30,
        reason: 'Stock count initial batch',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      final balBefore = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(balBefore['available'], equals(30));

      // 2. Start stock count
      final startRes = await stockCountRepo.startStockCount(
        locationId: runOwnedLocation.id,
        notes: 'Closeout physical count audit',
      );
      final countId = startRes['count_id'] as String;

      // 3. Snapshot shows expected 30
      final lines = await client
          .from('stock_count_lines')
          .select('variant_id, expected_qty')
          .eq('count_id', countId);

      final linesToSubmit = (lines as List).map((l) {
        final vId = l['variant_id'] as String;
        final exp = (l['expected_qty'] as num?)?.toInt() ?? 0;
        if (vId == runOwnedVariant.id) {
          return {
            'variant_id': vId,
            'counted_qty': 35, // 30 expected, 35 counted (+5 variance)
            'reason': 'Found 5 extra units during physical audit',
          };
        } else {
          return {
            'variant_id': vId,
            'counted_qty': exp,
          };
        }
      }).toList();

      // 4. Submit and complete
      await stockCountRepo.submitStockCount(countId: countId, lines: linesToSubmit);
      final completeRes = await stockCountRepo.completeStockCount(countId: countId);
      expect(completeRes['success'], isTrue);

      // 5. Balance at runOwnedLocation is now 35
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(35));

      // 6. Atelier balance is completely untouched (still 105)
      final balAtelier = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAtelier['available'], equals(105));
    });
  });

  group('CHECK 3 — POSITIVE-QUANTITY INVENTORY IMPORT VERIFICATION', () {
    test('1. Valid positive-quantity import parses, executes RPC and updates stock', () async {
      final sku = 'SKU-CO-POS-$runTimestamp';
      final csvContent = '''
Product Name,SKU,Quantity,Cost Price,Selling Price,Location,Category
Closeout Import Coat $runTimestamp,$sku,25,1500,4500,${runOwnedLocation.name},Outerwear
'''.trim();

      // 1. Parsing
      final bytes = utf8.encode(csvContent);
      final parser = InventoryFileParser();
      final draft = parser.parse(fileName: 'closeout_import.csv', bytes: bytes);
      expect(draft.totalRows, equals(1));
      expect(draft.rows[0][1], equals(sku));
      expect(draft.rows[0][2], equals('25'));

      // 2. Create job record
      final jobInsert = await client
          .from('inventory_import_jobs')
          .insert({
            'business_id': targetBizId,
            'source_filename': 'closeout_import.csv',
            'source_format': 'csv',
            'status': 'importing',
            'total_rows': 1,
            'accepted_rows': 0,
            'rejected_rows': 0,
            'created_by': client.auth.currentUser!.id,
          })
          .select('id')
          .single();
      final jobId = jobInsert['id'] as String;

      // 3. Execute process_inventory_import RPC
      final rpcRes = await client.rpc(
        'process_inventory_import',
        params: {
          'payload': {
            'job_id': jobId,
            'business_id': targetBizId,
            'skip_errors': true,
            'rows': [
              {
                'product_name': 'Closeout Import Coat $runTimestamp',
                'sku': sku,
                'quantity': '25',
                'cost_price': '1500',
                'retail_price': '4500',
                'location': runOwnedLocation.name,
                'category': 'Outerwear',
              }
            ],
          },
        },
      );

      expect(rpcRes['success'], isTrue);
      expect(rpcRes['accepted_rows'], equals(1));
      expect(rpcRes['rejected_rows'], equals(0));

      // 4. Verify variant created
      final varRow = await client
          .from('product_variants')
          .select()
          .eq('sku', sku)
          .single();
      expect(varRow['sku'], equals(sku));

      // 5. Verify available balance is exactly 25
      final bal = await inventoryRepo.getVariantBalances(
        variantId: varRow['id'],
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(25));

      // 6. Verify immutable ledger event
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('variant_id', varRow['id'])
          .eq('location_id', runOwnedLocation.id);
      expect(ledgerRows.length, equals(1));
      final ledger = ledgerRows.first;
      expect(ledger['event_type'], equals('stock_in'));
      expect(ledger['quantity_delta'], equals(25));
      expect(ledger['available_delta'], equals(25));
      expect(ledger['source'], equals('import'));
      expect(ledger['reference_type'], equals('inventory_import'));
      expect(ledger['reference_id'], equals(jobId));
    });

    test('2. Re-importing exact file does NOT duplicate stock', () async {
      final sku = 'SKU-CO-POS-$runTimestamp';

      // Retrieve variant created in previous test
      final varRow = await client
          .from('product_variants')
          .select()
          .eq('sku', sku)
          .single();

      // Create a second import job for re-import attempt
      final jobInsert2 = await client
          .from('inventory_import_jobs')
          .insert({
            'business_id': targetBizId,
            'source_filename': 'closeout_import_retry.csv',
            'source_format': 'csv',
            'status': 'importing',
            'total_rows': 1,
            'accepted_rows': 0,
            'rejected_rows': 0,
            'created_by': client.auth.currentUser!.id,
          })
          .select('id')
          .single();
      final jobId2 = jobInsert2['id'] as String;

      // Re-submit the identical row with quantity 25
      final rpcRes2 = await client.rpc(
        'process_inventory_import',
        params: {
          'payload': {
            'job_id': jobId2,
            'business_id': targetBizId,
            'skip_errors': true,
            'rows': [
              {
                'product_name': 'Closeout Import Coat $runTimestamp',
                'sku': sku,
                'quantity': '25',
                'cost_price': '1500',
                'retail_price': '4500',
                'location': runOwnedLocation.name,
                'category': 'Outerwear',
              }
            ],
          },
        },
      );

      expect(rpcRes2['success'], isTrue);

      // Verify balance did NOT double: still 25 (not 50)
      final bal = await inventoryRepo.getVariantBalances(
        variantId: varRow['id'],
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(25));

      // No new ledger row was created
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', varRow['id'])
          .eq('location_id', runOwnedLocation.id);
      expect(ledgerRows.length, equals(1));
    });

    test('3. Invalid row handling: skip_errors=true records error and continues', () async {
      final validSku = 'SKU-CO-VALID-$runTimestamp';
      final invalidSku = 'SKU-CO-INVALID-$runTimestamp';

      final jobInsert = await client
          .from('inventory_import_jobs')
          .insert({
            'business_id': targetBizId,
            'source_filename': 'mixed_batch.csv',
            'source_format': 'csv',
            'status': 'importing',
            'total_rows': 2,
            'accepted_rows': 0,
            'rejected_rows': 0,
            'created_by': client.auth.currentUser!.id,
          })
          .select('id')
          .single();
      final jobId = jobInsert['id'] as String;

      final rpcRes = await client.rpc(
        'process_inventory_import',
        params: {
          'payload': {
            'job_id': jobId,
            'business_id': targetBizId,
            'skip_errors': true,
            'rows': [
              {
                'product_name': 'Valid Product $runTimestamp',
                'sku': validSku,
                'quantity': '10',
                'location': runOwnedLocation.name,
              },
              {
                'product_name': 'Invalid Product $runTimestamp',
                'sku': invalidSku,
                'quantity': '-99', // Negative quantity is invalid
                'location': runOwnedLocation.name,
              },
            ],
          },
        },
      );

      expect(rpcRes['success'], isTrue);
      expect(rpcRes['accepted_rows'], equals(1));
      expect(rpcRes['rejected_rows'], equals(1));

      // Error row recorded in inventory_import_errors
      final errors = await client
          .from('inventory_import_errors')
          .select()
          .eq('job_id', jobId);
      expect(errors.isNotEmpty, isTrue);
      expect(errors.first['code'], equals('ROW_VALIDATION_ERROR'));
    });
  });

  group('CHECK 4 — SHARED PILOT BUSINESS LEDGER READ-ONLY INVARIANT', () {
    test('Shared pilot tenant ledger count remains exactly 47', () async {
      final countRes = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(countRes.length, equals(47));
    });
  });
}
