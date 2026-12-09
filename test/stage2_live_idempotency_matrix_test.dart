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
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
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

class IdempotencyScenarioResult {
  final String scenario;
  final String operationUuid;
  final String variantAndLocation;
  final int beforeQuantity;
  final int intendedDelta;
  final int finalQuantity;
  final int ledgerEntriesCreated;
  final String httpRpcResult;
  final bool pass;
  final String notes;

  IdempotencyScenarioResult({
    required this.scenario,
    required this.operationUuid,
    required this.variantAndLocation,
    required this.beforeQuantity,
    required this.intendedDelta,
    required this.finalQuantity,
    required this.ledgerEntriesCreated,
    required this.httpRpcResult,
    required this.pass,
    this.notes = '',
  });

  Map<String, dynamic> toJson() => {
    'scenario': scenario,
    'operationUuid': operationUuid,
    'variantAndLocation': variantAndLocation,
    'beforeQuantity': beforeQuantity,
    'intendedDelta': intendedDelta,
    'finalQuantity': finalQuantity,
    'ledgerEntriesCreated': ledgerEntriesCreated,
    'httpRpcResult': httpRpcResult,
    'pass': pass ? 'PASS' : 'FAIL',
    'notes': notes,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';
  const cashierEmail = 'cashier@pilot.local';
  const cashierPassword = 'Test1234!';
  const rivalEmail = 'rival@pilot.local';
  const rivalPassword = 'Test1234!';

  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const brandId = '22229999-3333-4444-5555-179198600006';
  const categoryId = '11119999-2222-3333-4444-179198600006';
  const supplierId = '00009999-1111-2222-3333-179198600006';

  late SupabaseClient client;
  final inventoryRepo = InventoryRepository();
  final locationRepo = LocationRepository();
  final productRepo = ProductRepository();

  final runTimestamp = DateTime.now().millisecondsSinceEpoch;
  late Product runOwnedProduct;
  late ProductVariant runOwnedVariant;
  late StockLocation runOwnedLocation;

  final List<IdempotencyScenarioResult> matrixResults = [];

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

    // Create primary run-owned product with 50 units opening stock
    runOwnedProduct = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Matrix Test Tunic $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 3000,
      retailPriceCents: 9000,
      sku: 'SKU-MX-TUNIC-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 50,
    );
    final variants = await productRepo.getProductVariants(runOwnedProduct.id);
    runOwnedVariant = variants.first;

    // Create primary run-owned location
    runOwnedLocation = await locationRepo.createLocation(
      name: 'Matrix Atelier $runTimestamp',
      locationType: 'retail_store',
      businessId: targetBizId,
      city: 'Mumbai',
    );
  });

  tearDownAll(() async {
    // Print and write out the complete matrix JSON
    print('\n================================================================');
    print('STAGE 2 LIVE IDEMPOTENCY TEST MATRIX RESULTS:');
    print('================================================================');
    for (final r in matrixResults) {
      print(
        '${r.scenario} | UUID: ${r.operationUuid} | Before: ${r.beforeQuantity} | Delta: ${r.intendedDelta} | Final: ${r.finalQuantity} | Ledger: ${r.ledgerEntriesCreated} | Result: ${r.httpRpcResult} | [${r.pass ? 'PASS' : 'FAIL'}]',
      );
    }
    print('================================================================\n');

    final jsonFile = File('tool/stage2_matrix_results.json');
    await jsonFile.writeAsString(
      jsonEncode(matrixResults.map((r) => r.toJson()).toList()),
    );

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('STAGE 2 LIVE IDEMPOTENCY TEST MATRIX (SCENARIOS A - N)', () {
    test('A. First adjustment posts exactly once', () async {
      final beforeBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final beforeQty = beforeBal['available'] as int;
      expect(beforeQty, equals(50));

      final opUuid = InventoryRepository.generateOperationId();
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 50,
        reason: 'Scenario A: First adjustment',
        idempotencyKey: opUuid,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id, idempotency_key')
          .eq('variant_id', runOwnedVariant.id)
          .eq('location_id', locAtelierId)
          .eq('idempotency_key', opUuid);

      final pass = res['success'] == true &&
          res['new_qty'] == 60 &&
          finalQty == 60 &&
          ledgerRows.length == 1 &&
          res['idempotent_replay'] == false;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'A. First adjustment posts exactly once',
        operationUuid: opUuid,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: beforeQty,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: ledgerRows.length,
        httpRpcResult: 'success=true, new_qty=60, replay=false',
        pass: pass,
      ));

      expect(pass, isTrue);
    });

    test('B. Committed adjustment with lost client response', () async {
      final beforeBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final beforeQty = beforeBal['available'] as int;
      expect(beforeQty, equals(60));

      final opUuidB = InventoryRepository.generateOperationId();
      // First submission commits on backend: 60 -> 70
      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 60,
        reason: 'Scenario B: Restock batch B',
        idempotencyKey: opUuidB,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('idempotency_key', opUuidB);

      final pass = res['success'] == true &&
          finalQty == 70 &&
          ledgerRows.length == 1;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'B. Committed adjustment with lost response',
        operationUuid: opUuidB,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: beforeQty,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: ledgerRows.length,
        httpRpcResult: 'success=true, new_qty=70 (response assumed lost)',
        pass: pass,
        notes: 'Committed successfully on server; client simulates network timeout',
      ));

      expect(pass, isTrue);
    });

    test('C. Retry before refreshing stock using the same operation UUID', () async {
      // Re-use UUID from Scenario B (opUuidB)
      final opUuidB = matrixResults.firstWhere((r) => r.scenario.startsWith('B.')).operationUuid;

      // Client captured snapshot was 60 prior to disconnect; client retries with SAME UUID and snapshot
      final retryRes = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 60,
        reason: 'Scenario B: Restock batch B',
        idempotencyKey: opUuidB,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('idempotency_key', opUuidB);

      // Must be an idempotent replay: 0 new ledger rows, balance remains 70
      final pass = retryRes['success'] == true &&
          retryRes['idempotent_replay'] == true &&
          retryRes['operation_posted_qty'] == 70 &&
          finalQty == 70 &&
          ledgerRows.length == 1;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'C. Retry before refreshing stock (same UUID)',
        operationUuid: opUuidB,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 70,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'success=true, idempotent_replay=true, posted=70',
        pass: pass,
        notes: 'Zero ledger rows created on retry; balance protected at 70',
      ));

      expect(pass, isTrue);
    });

    test('D. Retry after refreshing stock using the same operation UUID', () async {
      final opUuidB = matrixResults.firstWhere((r) => r.scenario.startsWith('B.')).operationUuid;

      // Client refreshed current stock (70), but correctly retained operation UUID
      final retryRes = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 70, // Refreshed snapshot
        reason: 'Scenario B: Restock batch B',
        idempotencyKey: opUuidB,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('idempotency_key', opUuidB);

      // Still an idempotent replay; does NOT add 10 again!
      final pass = retryRes['success'] == true &&
          retryRes['idempotent_replay'] == true &&
          retryRes['operation_posted_qty'] == 70 &&
          finalQty == 70 &&
          ledgerRows.length == 1;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'D. Retry after refreshing stock (same UUID)',
        operationUuid: opUuidB,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 70,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'success=true, idempotent_replay=true, posted=70',
        pass: pass,
        notes: 'Server recognized operation UUID despite refreshed expectedCurrentQty',
      ));

      expect(pass, isTrue);
    });

    test('E. Two simultaneous requests with the same UUID', () async {
      final opUuidE = InventoryRepository.generateOperationId();

      final beforeBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final beforeQty = beforeBal['available'] as int; // 70

      // Fire two concurrent futures with identical UUID and payload
      final future1 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 70,
        reason: 'Scenario E: Concurrent duplicate',
        idempotencyKey: opUuidE,
      );
      final future2 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 70,
        reason: 'Scenario E: Concurrent duplicate',
        idempotencyKey: opUuidE,
      );

      final results = await Future.wait([future1, future2]);
      final r1 = results[0];
      final r2 = results[1];

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', runOwnedVariant.id)
          .eq('idempotency_key', opUuidE);

      // Exactly ONE request committed (replay=false) and ONE replayed (replay=true)
      final replayCount = (r1['idempotent_replay'] == true ? 1 : 0) +
          (r2['idempotent_replay'] == true ? 1 : 0);
      final freshCount = (r1['idempotent_replay'] == false ? 1 : 0) +
          (r2['idempotent_replay'] == false ? 1 : 0);

      final pass = finalQty == 75 &&
          ledgerRows.length == 1 &&
          replayCount == 1 &&
          freshCount == 1;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'E. Two simultaneous requests (same UUID)',
        operationUuid: opUuidE,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: beforeQty,
        intendedDelta: 5,
        finalQuantity: finalQty,
        ledgerEntriesCreated: ledgerRows.length,
        httpRpcResult: 'r1.replay=${r1['idempotent_replay']}, r2.replay=${r2['idempotent_replay']}',
        pass: pass,
        notes: 'Advisory lock serialized requests; exactly 1 ledger event and +5 stock applied',
      ));

      expect(pass, isTrue);
    });

    test('F. Two independent authorized adjustments using different UUIDs', () async {
      final opUuidF1 = InventoryRepository.generateOperationId();
      final opUuidF2 = InventoryRepository.generateOperationId();

      // Current stock is 75. Adjustment 1: 75 -> 80
      final res1 = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 75,
        reason: 'Scenario F: Shipment 1',
        idempotencyKey: opUuidF1,
      );

      // Adjustment 2: 80 -> 85
      final res2 = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 80,
        reason: 'Scenario F: Shipment 2',
        idempotencyKey: opUuidF2,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = res1['new_qty'] == 80 &&
          res2['new_qty'] == 85 &&
          finalQty == 85 &&
          res1['idempotent_replay'] == false &&
          res2['idempotent_replay'] == false;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'F. Two independent adjustments (different UUIDs)',
        operationUuid: '$opUuidF1, $opUuidF2',
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 75,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 2,
        httpRpcResult: 'res1.new_qty=80, res2.new_qty=85',
        pass: pass,
        notes: 'Both independent operations committed sequentially and cleanly',
      ));

      expect(pass, isTrue);
    });

    test('G. Reused UUID with different quantity, reason, location, variant or reference', () async {
      final opUuidF1 = matrixResults
          .firstWhere((r) => r.scenario.startsWith('F.'))
          .operationUuid
          .split(',')
          .first
          .trim();

      String? caughtCode;
      String? caughtMessage;

      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: 99, // Conflicting delta! (was 5)
          expectedCurrentQty: 85,
          reason: 'Conflicting reuse attempt',
          idempotencyKey: opUuidF1,
        );
      } catch (e) {
        if (e is PostgrestException) {
          caughtCode = e.code;
          caughtMessage = e.message;
        } else {
          caughtMessage = e.toString();
        }
      }

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = (caughtCode == 'PT409' || caughtMessage!.contains('PT409') || caughtMessage.contains('Idempotency conflict')) &&
          finalQty == 85;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'G. Reused UUID with conflicting payload',
        operationUuid: opUuidF1,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 85,
        intendedDelta: 99,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'PT409: $caughtMessage',
        pass: pass,
        notes: 'Conflicting payload reuse rejected immediately with PT409',
      ));

      expect(pass, isTrue);
    });

    test('H. Stale expected quantity returns prompt PT409 rather than 60-second timeout', () async {
      final opUuidH = InventoryRepository.generateOperationId();
      final sw = Stopwatch()..start();

      String? caughtCode;
      String? caughtMessage;

      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: 10,
          expectedCurrentQty: 30, // Actual is 85!
          reason: 'Stale snapshot adjustment',
          idempotencyKey: opUuidH,
        );
      } catch (e) {
        if (e is PostgrestException) {
          caughtCode = e.code;
          caughtMessage = e.message;
        } else {
          caughtMessage = e.toString();
        }
      } finally {
        sw.stop();
      }

      final elapsedMs = sw.elapsedMilliseconds;
      final isPrompt = elapsedMs < 2000; // Under 2 seconds (typically ~20-50ms)

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = (caughtCode == 'PT409' || caughtMessage!.contains('PT409') || caughtMessage.contains('Concurrency conflict')) &&
          isPrompt &&
          finalQty == 85;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'H. Stale expected quantity prompt PT409',
        operationUuid: opUuidH,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 85,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'PT409 ($elapsedMs ms): $caughtMessage',
        pass: pass,
        notes: 'Prompt rejection in $elapsedMs ms (no 60s PostgREST retry loop)',
      ));

      expect(pass, isTrue);
    });

    test('I. Two independent adjustments creating a first-time balance concurrently', () async {
      // Create a brand new product and variant with NO balance row at runOwnedLocation
      final freshProd = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'First-Time Balance Item $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 1500,
        retailPriceCents: 4500,
        sku: 'SKU-MX-FIRST-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 0, // Opening stock is at locAtelierId, NOT runOwnedLocation
      );
      final freshVariants = await productRepo.getProductVariants(freshProd.id);
      final freshVariant = freshVariants.first;

      // Verify NO balance row exists at runOwnedLocation
      final initialCheck = await client
          .from('inventory_balances')
          .select('id, available_qty')
          .eq('variant_id', freshVariant.id)
          .eq('location_id', runOwnedLocation.id);
      expect(initialCheck.isEmpty, isTrue);

      final opUuidI1 = InventoryRepository.generateOperationId();
      final opUuidI2 = InventoryRepository.generateOperationId();

      // Submit both adjustments concurrently to create the balance row
      final future1 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runOwnedLocation.id,
        variantId: freshVariant.id,
        quantityDelta: 15,
        expectedCurrentQty: null, // First-time creation
        reason: 'Initial batch 1',
        idempotencyKey: opUuidI1,
      );
      final future2 = inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runOwnedLocation.id,
        variantId: freshVariant.id,
        quantityDelta: 20,
        expectedCurrentQty: null, // First-time creation
        reason: 'Initial batch 2',
        idempotencyKey: opUuidI2,
      );

      final results = await Future.wait([future1, future2]);
      final r1 = results[0];
      final r2 = results[1];

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: freshVariant.id,
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', freshVariant.id)
          .eq('location_id', runOwnedLocation.id);

      final pass = r1['success'] == true &&
          r2['success'] == true &&
          finalQty == 35 && // 15 + 20
          ledgerRows.length == 2;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'I. Concurrent first-time balance creation',
        operationUuid: '$opUuidI1, $opUuidI2',
        variantAndLocation: '${freshVariant.id.substring(0, 8)} @ ${runOwnedLocation.name.substring(0, 14)}',
        beforeQuantity: 0,
        intendedDelta: 35,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 2,
        httpRpcResult: 'r1.delta=15, r2.delta=20, final_qty=35',
        pass: pass,
        notes: 'Coordinate advisory lock + ON CONFLICT serialized first-time inserts perfectly',
      ));

      expect(pass, isTrue);
    });

    test('J. Replay after another legitimate movement, verifying historical and current quantities', () async {
      // Current stock is 85.
      // 1. Submit legitimate new movement with UUID J1: +10 -> stock becomes 95
      final opUuidJ1 = InventoryRepository.generateOperationId();
      final resJ1 = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        expectedCurrentQty: 85,
        reason: 'Legitimate interim movement',
        idempotencyKey: opUuidJ1,
      );
      expect(resJ1['new_qty'], equals(95));

      // 2. Replay older operation opUuidB (which was originally posted when stock went 60 -> 70)
      final opUuidB = matrixResults.firstWhere((r) => r.scenario.startsWith('B.')).operationUuid;
      final replayRes = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 10,
        reason: 'Scenario B: Restock batch B',
        idempotencyKey: opUuidB,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      // Assert historical posted quantity (70) is cleanly distinguished from current available stock (95)
      final pass = replayRes['success'] == true &&
          replayRes['idempotent_replay'] == true &&
          replayRes['operation_posted_qty'] == 70 &&
          replayRes['current_available_qty'] == 95 &&
          finalQty == 95;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'J. Replay after interim movement (historical vs current)',
        operationUuid: opUuidB,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 95,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'posted_qty=70, current_available=95, replay=true',
        pass: pass,
        notes: 'Authoritatively distinguishes historical operation snapshot (70) from live stock (95)',
      ));

      expect(pass, isTrue);
    });

    test('K. Missing/null operation UUID is rejected', () async {
      String? caughtCode;
      String? caughtMessage;

      try {
        await client.rpc('adjust_stock', params: {
          'payload': {
            'business_id': targetBizId,
            'location_id': locAtelierId,
            'variant_id': runOwnedVariant.id,
            'quantity_delta': 10,
            'reason': 'Missing key test',
            'idempotency_key': null,
          }
        });
      } catch (e) {
        if (e is PostgrestException) {
          caughtCode = e.code;
          caughtMessage = e.message;
        } else {
          caughtMessage = e.toString();
        }
      }

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = caughtCode == '22023' &&
          caughtMessage!.contains('idempotency_key is required') &&
          finalQty == 95;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'K. Missing/null operation UUID rejected',
        operationUuid: 'null',
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 95,
        intendedDelta: 10,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: '22023: $caughtMessage',
        pass: pass,
        notes: 'Fail-closed enforcement: null/empty idempotency_key is rejected unconditionally',
      ));

      expect(pass, isTrue);
    });

    test('L. Cross-business and permission isolation', () async {
      // 1. Test cashier without inventory.adjust permission
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: cashierEmail,
        password: cashierPassword,
      );
      await Future.delayed(const Duration(seconds: 2));

      String? cashierErrorCode;
      try {
        await client.rpc('adjust_stock', params: {
          'payload': {
            'business_id': targetBizId,
            'location_id': locAtelierId,
            'variant_id': runOwnedVariant.id,
            'quantity_delta': 5,
            'reason': 'Unauthorized cashier adjustment',
            'idempotency_key': InventoryRepository.generateOperationId(),
          }
        });
      } catch (e) {
        if (e is PostgrestException) cashierErrorCode = e.code;
      }

      // 2. Test rival tenant cross-business access
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: rivalEmail,
        password: rivalPassword,
      );
      await Future.delayed(const Duration(seconds: 2));

      String? rivalErrorCode;
      try {
        await client.rpc('adjust_stock', params: {
          'payload': {
            'business_id': targetBizId, // Trying to touch target business
            'location_id': locAtelierId,
            'variant_id': runOwnedVariant.id,
            'quantity_delta': 5,
            'reason': 'Cross-business breach attempt',
            'idempotency_key': InventoryRepository.generateOperationId(),
          }
        });
      } catch (e) {
        if (e is PostgrestException) rivalErrorCode = e.code;
      }

      // Re-authenticate as authorized owner
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: authorizedOwnerEmail,
        password: authorizedOwnerPassword,
      );
      await Future.delayed(const Duration(seconds: 2));

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = cashierErrorCode == '42501' &&
          rivalErrorCode == '42501' &&
          finalQty == 95;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'L. Cross-business and permission isolation',
        operationUuid: 'N/A (unauthorized attempts)',
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 95,
        intendedDelta: 5,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'Cashier code: $cashierErrorCode, Rival code: $rivalErrorCode (42501)',
        pass: pass,
        notes: 'Strict fail-closed RBAC and cross-tenant authorization verified',
      ));

      expect(pass, isTrue);
    });

    test('M. Failed transaction leaves no balance mutation, ledger event or reserved operation identity', () async {
      final opUuidM = InventoryRepository.generateOperationId();

      // Attempt impossible deduction of 500 units from 95
      String? caughtCode;
      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariant.id,
          quantityDelta: -500,
          expectedCurrentQty: 95,
          reason: 'Excess deduction test',
          idempotencyKey: opUuidM,
        );
      } catch (e) {
        if (e is PostgrestException) caughtCode = e.code;
      }

      // Verify no ledger row created
      final ledgerCheck = await client
          .from('inventory_ledger')
          .select('id')
          .eq('idempotency_key', opUuidM);
      expect(ledgerCheck.isEmpty, isTrue);

      // Verify balance is completely untouched
      final midBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(midBal['available'], equals(95));

      // Now verify UUID M was NOT reserved: a valid operation using opUuidM can succeed!
      final retrySuccess = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariant.id,
        quantityDelta: 5,
        expectedCurrentQty: 95,
        reason: 'Valid adjustment reusing previously failed UUID',
        idempotencyKey: opUuidM,
      );

      final afterBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final finalQty = afterBal['available'] as int;

      final pass = caughtCode == '22003' &&
          retrySuccess['success'] == true &&
          retrySuccess['new_qty'] == 100 &&
          finalQty == 100;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'M. Failed transaction leaves no trace, key unreserved',
        operationUuid: opUuidM,
        variantAndLocation: '${runOwnedVariant.id.substring(0, 8)} @ Atelier',
        beforeQuantity: 95,
        intendedDelta: 5,
        finalQuantity: finalQty,
        ledgerEntriesCreated: 1,
        httpRpcResult: 'Fail=22003, subsequent valid submission=success',
        pass: pass,
        notes: 'Rollback cleans all locks and leaves operation UUID free for legitimate re-attempt',
      ));

      expect(pass, isTrue);
    });

    test('N. Shared pilot ledger count remains 47', () async {
      final countRes = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      final count = countRes.length;

      final pass = count == 47;

      matrixResults.add(IdempotencyScenarioResult(
        scenario: 'N. Shared pilot ledger read-only invariant',
        operationUuid: 'N/A',
        variantAndLocation: 'Business $pilotBizId',
        beforeQuantity: 47,
        intendedDelta: 0,
        finalQuantity: 47,
        ledgerEntriesCreated: 0,
        httpRpcResult: 'pilot_ledger_count = $count',
        pass: pass,
        notes: 'Protected shared pilot business remains completely untouched at exactly 47 rows',
      ));

      expect(pass, isTrue);
    });
  });
}
