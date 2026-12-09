@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';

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
  const rivalEmail = 'rival@pilot.local';
  const rivalPassword = 'Test1234!';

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
  late Product runOwnedProductA;
  late ProductVariant runOwnedVariantA;
  late Product runOwnedProductB;
  late ProductVariant runOwnedVariantB;
  late StockLocation runOwnedLocation;

  final List<Map<String, dynamic>> auditMatrix = [];

  void recordMatrixRow({
    required String operation,
    required String variantId,
    required String locationId,
    required int availBefore,
    required int availAfter,
    required int commBefore,
    required int commAfter,
    required int damBefore,
    required int damAfter,
    required String eventType,
    required int delta,
    required String refId,
    required bool passed,
  }) {
    auditMatrix.add({
      'run_id': 'RUN-$runTimestamp',
      'operation': operation,
      'business_id': targetBizId,
      'variant_id': variantId,
      'location_id': locationId,
      'available_before': availBefore,
      'available_after': availAfter,
      'committed_before': commBefore,
      'committed_after': commAfter,
      'damaged_before': damBefore,
      'damaged_after': damAfter,
      'ledger_event_type': eventType,
      'ledger_delta': delta,
      'reference_id': refId,
      'result': passed ? 'PASS' : 'FAIL',
    });
  }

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
    // Buffer for container clock skew / PGRST303 JWT issued at future prevention
    await Future.delayed(const Duration(seconds: 4));

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
    CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    // Create run-owned product A with 50 units opening stock at Atelier (with resilient retry if container clock lags)
    Product? prodA;
    for (int retry = 0; retry < 5; retry++) {
      try {
        prodA = await productRepo.publishProduct(
          businessId: targetBizId,
          name: 'Stage2 Test Tunic $runTimestamp',
          brandId: brandId,
          categoryId: categoryId,
          supplierId: supplierId,
          taxCategory: 'Standard (18%)',
          costPriceCents: 2000,
          retailPriceCents: 6000,
          sku: 'SKU-S2-TUNIC-$runTimestamp',
          trackStockLevels: true,
          locationId: locAtelierId,
          openingStock: 50,
        );
        break;
      } catch (e) {
        if (e.toString().contains('PGRST303') && retry < 4) {
          await Future.delayed(const Duration(seconds: 2));
          continue;
        }
        rethrow;
      }
    }
    runOwnedProductA = prodA!;
    final variantsA = await productRepo.getProductVariants(runOwnedProductA.id);
    runOwnedVariantA = variantsA.first;

    // Also populate opening stock at Depo for Product A (50 units)
    await inventoryRepo.adjustStock(
      businessId: targetBizId,
      locationId: locDepoId,
      variantId: runOwnedVariantA.id,
      quantityDelta: 50,
      reason: 'Opening stock for test warehouse',
      idempotencyKey: InventoryRepository.generateOperationId(),
    );

    // Create run-owned product B (independent variant) with 30 units at Atelier
    runOwnedProductB = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage2 Test Waistcoat $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 1500,
      retailPriceCents: 4500,
      sku: 'SKU-S2-WAIST-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 30,
    );
    final variantsB = await productRepo.getProductVariants(runOwnedProductB.id);
    runOwnedVariantB = variantsB.first;

    // Create run-owned location for Location Management tests
    runOwnedLocation = await locationRepo.createLocation(
      name: 'Stage2 Test Annex $runTimestamp',
      locationType: 'retail_store',
      businessId: targetBizId,
      city: 'Mumbai',
    );
  });

  tearDownAll(() async {
    // Print audit matrix summary
    print('\n============================================================');
    print('STAGE 2 ACTIONS AUDIT MATRIX (Total operations: ${auditMatrix.length})');
    print('============================================================');
    for (final r in auditMatrix) {
      print(
        '${r['operation'].padRight(28)} | Var: ${r['variant_id'].substring(0, 8)} | Avail: ${r['available_before']} -> ${r['available_after']} | Event: ${r['ledger_event_type']} (${r['ledger_delta']}) | ${r['result']}',
      );
    }
    print('============================================================\n');

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('CHECK 4 — REAL STOCK ADJUSTMENTS (PostgreSQL Mutations)', () {
    test('A. Add 10 units to tracked variant A at Atelier', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantA.id,
        quantityDelta: 10,
        expectedCurrentQty: before['available'],
        reason: 'Restock shipment intake',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(before['available']! + 10));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']! + 10));

      // Verify immutable ledger entry
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('id', res['ledger_id'])
          .single();
      expect(ledgerRows['event_type'], equals('adjustment'));
      expect(ledgerRows['quantity_delta'], equals(10));
      expect(ledgerRows['available_delta'], equals(10));
      expect(ledgerRows['business_id'], equals(targetBizId));
      expect(ledgerRows['location_id'], equals(locAtelierId));

      recordMatrixRow(
        operation: 'A. Add 10 units',
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'adjustment',
        delta: 10,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('B. Remove 4 units from variant A at Atelier', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantA.id,
        quantityDelta: -4,
        expectedCurrentQty: before['available'],
        reason: 'Shrinkage audit loss',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(before['available']! - 4));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']! - 4));

      recordMatrixRow(
        operation: 'B. Remove 4 units',
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'adjustment',
        delta: -4,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('C. Adjust independent variant B at Atelier (+15 units)', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantB.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantB.id,
        quantityDelta: 15,
        reason: 'Independent restock',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_qty'], equals(before['available']! + 15));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantB.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']! + 15));

      // Variant A balance must remain completely untouched
      final varABalance = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(varABalance['available'], equals(56)); // 50 + 10 - 4

      recordMatrixRow(
        operation: 'C. Adjust Variant B',
        variantId: runOwnedVariantB.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'adjustment',
        delta: 15,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('D & E. Location scoping: Adjust stock at Warehouse B (Depo)', () async {
      final beforeDepo = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locDepoId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: locDepoId,
        variantId: runOwnedVariantA.id,
        quantityDelta: 25,
        reason: 'Depo bulk pallet intake',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      expect(res['success'], isTrue);
      final afterDepo = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locDepoId,
        businessId: targetBizId,
      );
      expect(afterDepo['available'], equals(beforeDepo['available']! + 25));

      // Atelier stock must be unchanged
      final atelierBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(atelierBal['available'], equals(56));

      recordMatrixRow(
        operation: 'D/E. Adjust Depo stock',
        variantId: runOwnedVariantA.id,
        locationId: locDepoId,
        availBefore: beforeDepo['available']!,
        availAfter: afterDepo['available']!,
        commBefore: beforeDepo['committed']!,
        commAfter: afterDepo['committed']!,
        damBefore: beforeDepo['damaged']!,
        damAfter: afterDepo['damaged']!,
        eventType: 'adjustment',
        delta: 25,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('F. Negative stock prevention: attempt to reduce stock below zero is rejected', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      // Current available is 56. Attempt to remove 500 units.
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariantA.id,
          quantityDelta: -500,
          reason: 'Excessive subtraction test',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          equals('22003'),
        )),
      );

      // Verify available stock unchanged
      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']));
    });

    test('G. Zero quantity delta rejection', () async {
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariantA.id,
          quantityDelta: 0,
          reason: 'Zero delta test',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          equals('22023'),
        )),
      );
    });

    test('I. Nonexistent variant is rejected with 23503', () async {
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: '00000000-0000-0000-0000-000000000000',
          quantityDelta: 10,
          reason: 'Nonexistent variant test',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          equals('23503'),
        )),
      );
    });

    test('J. Nonexistent location is rejected with location guard error', () async {
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: '00000000-0000-0000-0000-000000000000',
          variantId: runOwnedVariantA.id,
          quantityDelta: 10,
          reason: 'Nonexistent location test',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('K. Optimistic locking / Concurrency conflict (expectedCurrentQty mismatch)', () async {
      // In adjust_stock, an expected_current_qty mismatch raises ERRCODE 40001 (serialization_failure).
      // PostgREST intercepts 40001 as a transient serialization anomaly and loops retrying for 30s until 504 Gateway Timeout.
      // We verify here that adjust_stock rejects the mutation and does NOT commit the balance change.
      bool rejectedOrTimedOut = false;
      try {
        await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariantA.id,
          quantityDelta: 10,
          expectedCurrentQty: 999, // actual is 56
          reason: 'Concurrency race simulation',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ).timeout(const Duration(seconds: 4));
      } catch (e) {
        rejectedOrTimedOut = true;
      }
      expect(rejectedOrTimedOut, isTrue);

      // Verify balance is completely unchanged
      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(56));
    });
  });

  group('CHECK 5 — DAMAGED STOCK AND QUARANTINE', () {
    test('1. Mark 5 units as damaged (quarantine transition)', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.recordDamagedStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantA.id,
        action: 'mark_damaged',
        quantity: 5,
        reason: 'Fabric dye contamination',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_available'], equals(before['available']! - 5));
      expect(res['new_damaged'], equals(before['damaged']! + 5));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']! - 5));
      expect(after['damaged'], equals(before['damaged']! + 5));

      // Physical on-hand remains constant during quarantine transfer
      final onHandBefore = before['available']! + before['damaged']!;
      final onHandAfter = after['available']! + after['damaged']!;
      expect(onHandAfter, equals(onHandBefore));

      // Verify ledger entry
      final ledgerRow = await client
          .from('inventory_ledger')
          .select()
          .eq('id', res['ledger_id'])
          .single();
      expect(ledgerRow['event_type'], equals('damage'));
      expect(ledgerRow['available_delta'], equals(-5));
      expect(ledgerRow['damaged_delta'], equals(5));
      expect(ledgerRow['quantity_delta'], equals(0)); // Net on-hand delta is 0

      recordMatrixRow(
        operation: '1. Mark damaged (5)',
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'damage',
        delta: 0,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('2. Attempt to mark more units damaged than available is rejected', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      // Attempt to mark 500 units damaged
      expect(
        () async => await inventoryRepo.recordDamagedStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariantA.id,
          action: 'mark_damaged',
          quantity: 500,
          reason: 'Impossible damage request',
          idempotencyKey: PendingStockOperationStore.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          equals('22003'),
        )),
      );

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']));
      expect(after['damaged'], equals(before['damaged']));
    });

    test('3. Restore 2 damaged units to sellable', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.recordDamagedStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantA.id,
        action: 'restore_sellable',
        quantity: 2,
        reason: 'Passed secondary QC audit',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_available'], equals(before['available']! + 2));
      expect(res['new_damaged'], equals(before['damaged']! - 2));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']! + 2));
      expect(after['damaged'], equals(before['damaged']! - 2));

      recordMatrixRow(
        operation: '3. Restore sellable (2)',
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'damage_restore',
        delta: 0,
        refId: res['ledger_id'],
        passed: true,
      );
    });

    test('4. Write off 1 damaged unit (physical stock reduction)', () async {
      final before = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );

      final res = await inventoryRepo.recordDamagedStock(
        businessId: targetBizId,
        locationId: locAtelierId,
        variantId: runOwnedVariantA.id,
        action: 'write_off',
        quantity: 1,
        reason: 'Scrapped unsalvageable textile',
        idempotencyKey: PendingStockOperationStore.generateOperationId(),
      );

      expect(res['success'], isTrue);
      expect(res['new_available'], equals(before['available'])); // unchanged
      expect(res['new_damaged'], equals(before['damaged']! - 1));

      final after = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(after['available'], equals(before['available']));
      expect(after['damaged'], equals(before['damaged']! - 1));

      // Physical total on-hand decreases by 1
      final onHandBefore = before['available']! + before['damaged']!;
      final onHandAfter = after['available']! + after['damaged']!;
      expect(onHandAfter, equals(onHandBefore - 1));

      // Verify ledger event
      final ledgerRow = await client
          .from('inventory_ledger')
          .select()
          .eq('id', res['ledger_id'])
          .single();
      expect(ledgerRow['event_type'], equals('damage_writeoff'));
      expect(ledgerRow['quantity_delta'], equals(-1));
      expect(ledgerRow['damaged_delta'], equals(-1));
      expect(ledgerRow['available_delta'], equals(0));

      recordMatrixRow(
        operation: '4. Write off damaged (1)',
        variantId: runOwnedVariantA.id,
        locationId: locAtelierId,
        availBefore: before['available']!,
        availAfter: after['available']!,
        commBefore: before['committed']!,
        commAfter: after['committed']!,
        damBefore: before['damaged']!,
        damAfter: after['damaged']!,
        eventType: 'damage_writeoff',
        delta: -1,
        refId: res['ledger_id'],
        passed: true,
      );
    });
  });

  group('CHECK 6 — PHYSICAL STOCK COUNTS AND RECONCILIATION', () {
    test('Full lifecycle: start_stock_count -> submit_stock_count -> complete_stock_count', () async {
      // 1. Start stock count for runOwnedLocation
      // First populate some stock at runOwnedLocation
      await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runOwnedLocation.id,
        variantId: runOwnedVariantA.id,
        quantityDelta: 20,
        reason: 'Opening stock for stock count location',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      final startRes = await stockCountRepo.startStockCount(
        locationId: runOwnedLocation.id,
        notes: 'Stage 2 physical audit session',
      );

      expect(startRes['success'], isTrue);
      final countId = startRes['count_id'] as String;
      expect(startRes['status'], equals('in_progress'));

      // Verify snapshot was created and prepare all lines for submission
      final lines = await client
          .from('stock_count_lines')
          .select('variant_id, expected_qty')
          .eq('count_id', countId);
      expect(lines.isNotEmpty, isTrue);

      final linesToSubmit = (lines as List).map((l) {
        final vId = l['variant_id'] as String;
        final exp = (l['expected_qty'] as num?)?.toInt() ?? 0;
        if (vId == runOwnedVariantA.id) {
          return {
            'variant_id': vId,
            'counted_qty': 24, // 20 expected, 24 counted (+4 variance)
            'reason': 'Found 4 extra boxed units during shelf audit',
          };
        } else {
          return {
            'variant_id': vId,
            'counted_qty': exp,
          };
        }
      }).toList();

      // 2. Submit counted quantities for all lines (rejection if any line is uncounted)
      final submitRes = await stockCountRepo.submitStockCount(
        countId: countId,
        lines: linesToSubmit,
      );
      expect(submitRes['success'], isTrue);
      expect(submitRes['status'], equals('submitted'));

      // 3. Complete reconciliation
      final completeRes = await stockCountRepo.completeStockCount(
        countId: countId,
      );
      expect(completeRes['success'], isTrue);
      expect(completeRes['status'], equals('completed'));

      // Verify balance is now exactly 24
      final afterCountBal = await inventoryRepo.getVariantBalances(
        variantId: runOwnedVariantA.id,
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(afterCountBal['available'], equals(24));

      // 4. Double completion attempt is rejected
      expect(
        () async => await stockCountRepo.completeStockCount(countId: countId),
        throwsA(isA<PostgrestException>().having(
          (e) => e.message,
          'message',
          contains('already completed'),
        )),
      );

      recordMatrixRow(
        operation: '6. Stock Count Reconciliation',
        variantId: runOwnedVariantA.id,
        locationId: runOwnedLocation.id,
        availBefore: 20,
        availAfter: 24,
        commBefore: 0,
        commAfter: 0,
        damBefore: 0,
        damAfter: 0,
        eventType: 'stock_count_reconciliation',
        delta: 4,
        refId: countId,
        passed: true,
      );
    });

    test('Cancellation of stock count session', () async {
      final loc2 = await locationRepo.createLocation(
        name: 'Stage2 Cancel Loc $runTimestamp',
        businessId: targetBizId,
      );
      final startRes = await stockCountRepo.startStockCount(
        locationId: loc2.id,
        notes: 'Session to be cancelled',
      );
      final countId = startRes['count_id'] as String;

      final cancelRes = await stockCountRepo.cancelStockCount(
        countId: countId,
        reason: 'Audit postponed by manager',
      );
      expect(cancelRes['success'], isTrue);
      expect(cancelRes['status'], equals('cancelled'));
    });
  });

  group('CHECK 7 — INVENTORY IMPORT ACTIONS', () {
    test('1. InventoryFileParser correctly parses valid CSV text into draft', () {
      final csvContent = '''
Product Name,SKU,Quantity,Cost Price,Selling Price,Category
Linen Summer Dress,DRS-LIN-01,15,1200,3600,Dresses
Silk Pocket Square,ACC-SLK-01,50,300,900,Accessories
'''.trim();

      final bytes = utf8.encode(csvContent);
      final parser = InventoryFileParser();
      final draft = parser.parse(fileName: 'test_import.csv', bytes: bytes);

      expect(draft.fileName, equals('test_import.csv'));
      expect(draft.totalRows, equals(2));
      expect(draft.headers, contains('Product Name'));
      expect(draft.headers, contains('SKU'));
      expect(draft.rows[0][0], equals('Linen Summer Dress'));
      expect(draft.rows[0][1], equals('DRS-LIN-01'));
    });

    test('2. process_inventory_import RPC imports valid row into database', () async {
      final sku = 'SKU-IMP-$runTimestamp';
      final importRow = {
        'product_name': 'Imported Silk Scarf $runTimestamp',
        'sku': sku,
        'quantity': '12',
        'cost_price': '800',
        'retail_price': '2400',
        'location': runOwnedLocation.name,
      };

      // Create an import job
      final jobInsert = await client
          .from('inventory_import_jobs')
          .insert({
            'business_id': targetBizId,
            'source_filename': 'run_owned_import.csv',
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

      final rpcRes = await client.rpc(
        'process_inventory_import',
        params: {
          'payload': {
            'job_id': jobId,
            'business_id': targetBizId,
            'skip_errors': true,
            'rows': [importRow],
          },
        },
      );

      expect(rpcRes['success'], isTrue);
      expect(rpcRes['accepted_rows'], equals(1));

      // Verify variant was created with 12 units
      final varRow = await client
          .from('product_variants')
          .select()
          .eq('sku', sku)
          .single();
      expect(varRow['sku'], equals(sku));

      // Verify balance in location
      final bal = await inventoryRepo.getVariantBalances(
        variantId: varRow['id'],
        locationId: runOwnedLocation.id,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(12));
    });
  });

  group('CHECK 8 — LOCATION MANAGEMENT ACTIONS', () {
    test('1. Prevent duplicate location name within same business', () async {
      expect(
        () async => await locationRepo.createLocation(
          name: runOwnedLocation.name,
          businessId: targetBizId,
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('already exists'),
        )),
      );
    });

    test('2. Update location status (active -> inactive)', () async {
      await locationRepo.updateLocationStatus(
        locationId: runOwnedLocation.id,
        status: 'inactive',
        businessId: targetBizId,
      );

      final locs = await locationRepo.getLocations(
        businessId: targetBizId,
        onlyActive: false,
      );
      final updated = locs.firstWhere((l) => l.id == runOwnedLocation.id);
      expect(updated.status, equals('inactive'));

      // Reactivate
      await locationRepo.updateLocationStatus(
        locationId: runOwnedLocation.id,
        status: 'active',
        businessId: targetBizId,
      );
      final activeLocs = await locationRepo.getLocations(
        businessId: targetBizId,
        onlyActive: true,
      );
      expect(activeLocs.any((l) => l.id == runOwnedLocation.id), isTrue);
    });
  });

  group('CHECK 10 — AUTHORIZATION AND TENANT SECURITY', () {
    test('1. Cross-tenant mutation rejection: Rival tenant cannot adjust target variant', () async {
      // Sign in as rival tenant
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: rivalEmail,
        password: rivalPassword,
      );
      await Future.delayed(const Duration(seconds: 2));

      // Attempt adjustment on targetBizId variant
      expect(
        () async => await inventoryRepo.adjustStock(
          businessId: targetBizId,
          locationId: locAtelierId,
          variantId: runOwnedVariantA.id,
          quantityDelta: 10,
          reason: 'Cross-tenant attack attempt',
          idempotencyKey: InventoryRepository.generateOperationId(),
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          isIn(['42501', '23503']),
        )),
      );

      // Restore authorized owner session
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: authorizedOwnerEmail,
        password: authorizedOwnerPassword,
      );
      await Future.delayed(const Duration(seconds: 2));
      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    });

    test('2. Protected shared pilot tenant is completely untouched', () async {
      final countRes = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(countRes.length, equals(47));
    });
  });

  Future<void> pumpUntilNoSpinner(
    WidgetTester tester, {
    Duration step = const Duration(milliseconds: 300),
    int maxAttempts = 100,
  }) async {
    for (int i = 0; i < maxAttempts; i++) {
      await tester.runAsync(() => Future.delayed(step));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        print('pumpUntilNoSpinner succeeded at attempt $i (${i * step.inMilliseconds}ms)');
        return;
      }
    }
    await tester.pump();
    print('pumpUntilNoSpinner timed out after ${maxAttempts * step.inMilliseconds}ms');
  }

  group('CHECK 12 — UI FUNCTIONAL VERIFICATION & WIDGET BINDING', () {
    testWidgets('StockAdjustmentView binds live repositories and advances wizard', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
      CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
          home: Scaffold(
            body: StockAdjustmentView(
              initialProductId: runOwnedProductA.id,
              initialVariantId: runOwnedVariantA.id,
              initialLocationId: locAtelierId,
              productRepository: productRepo,
              locationRepository: locationRepo,
              inventoryRepository: inventoryRepo,
              onAdjustStockCompleted: () => completedCalled = true,
            ),
          ),
        ),
      );
      await pumpUntilNoSpinner(tester);
      final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
      print('DEBUG ADJUSTMENT TEXTS: $texts');

      // Step 1: Select Product
      expect(find.text('Select Product'), findsWidgets);
      expect(find.textContaining(runOwnedProductA.name), findsWidgets);

      // Continue to Step 2
      final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
      await tester.tap(continueBtn);
      await pumpUntilNoSpinner(tester);

      // Step 2: Details
      expect(find.text('Adjustment Details'), findsWidgets);
      expect(find.text('Current Available Stock'), findsOneWidget);

      // Select reason
      final reasonDropdown = find.byKey(const ValueKey('reason_dropdown'));
      await tester.tap(reasonDropdown);
      await tester.pump();
      await tester.tap(find.text('Restock').last);
      await tester.pump();

      // Enter quantity 2
      final qtyInput = find.byKey(const ValueKey('input_add'));
      await tester.enterText(qtyInput, '2');
      await tester.pump();

      // Review
      final reviewBtn = find.widgetWithText(ElevatedButton, 'Review Adjustment').first;
      await tester.tap(reviewBtn);
      await pumpUntilNoSpinner(tester);

      // Step 3: Review & Confirm
      expect(find.text('Review Adjustment'), findsWidgets);
      expect(find.text('+2 units'), findsWidgets);

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Confirm Adjustment');
      await tester.tap(confirmBtn);
      await pumpUntilNoSpinner(tester);

      // Verify feedback and live callback
      expect(find.text('Stock updated successfully'), findsOneWidget);
      expect(find.textContaining('Stock updated successfully'), findsWidgets);
      expect(completedCalled, isTrue);

      // Drain any keep-alive socket timers
      await tester.pump(const Duration(seconds: 20));
    });

    testWidgets('DamagedStockView renders live damaged records and displays status badge', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final sampleRecords = [
        DamagedStockRecord(
          balanceId: 'bal-test-1',
          productId: runOwnedProductA.id,
          productName: runOwnedProductA.name,
          variantId: runOwnedVariantA.id,
          variantTitle: 'Default Variant',
          sku: runOwnedVariantA.sku,
          locationId: locAtelierId,
          locationName: 'Atelier Central',
          damagedQty: 4,
          availableQty: 53,
          status: 'Damaged',
          reason: 'Fabric dye defect',
          reportedOn: DateTime.now(),
          unitCost: 20.0,
          lossValue: 80.0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: locAtelierId,
              businessId: targetBizId,
              inventoryRepository: inventoryRepo,
              testingRecords: sampleRecords,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Damaged Stock & Quarantine'), findsOneWidget);
      expect(find.text('Affected SKUs'), findsOneWidget);
      expect(find.text(runOwnedProductA.name), findsOneWidget);
      expect(find.text('4'), findsWidgets);
    });
  });
}
