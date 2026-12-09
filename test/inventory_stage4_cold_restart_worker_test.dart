@Tags(['live_local_docker'])
library;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';

void main() {
  const testBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const rivalBizId = '99999999-9999-9999-9999-999999999999';
  const testUserId = 'b5859677-b28c-4154-8f10-444b2232770c';
  const testLocId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const testVarId1 = 'var_stage4_cold_restart_001';
  const testVarId2 = 'var_stage4_cold_restart_002';
  const opId1 = '00000004-aaaa-4000-a000-000000000001';
  const opId2 = '00000004-aaaa-4000-a000-000000000002';

  group('STAGE 4 NATIVE COLD-RESTART WORKERS', () {
    test('Worker A: Pre-dispatch persistence before cold process exit', () async {
      final store = PendingStockOperationStore.instance;

      final op1 = PendingStockOperation(
        operationId: opId1,
        businessId: testBizId,
        userId: testUserId,
        locationId: testLocId,
        variantId: testVarId1,
        sku: 'SKU-COLD-01',
        productName: 'Cold Restart Blazer',
        variantTitle: 'Size M / Navy',
        quantityDelta: 10,
        expectedCurrentQty: 0,
        reason: 'Restock shipment',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );

      // Persist to durable disk storage
      await store.recordInFlight(op1);

      // Verify immediate in-memory and disk existence
      final loaded = store.getPendingOperation(opId1);
      expect(loaded, isNotNull);
      expect(loaded!.status, 'in_flight');
      expect(loaded.quantityDelta, 10);

      debugPrint('[WORKER A SUCCESS] Recorded op1 in_flight and flushed to disk.');
    });

    test('Worker B: Independent OS process recovery and multi-operation staging', () async {
      // Worker B is launched in a brand new OS process
      final store = PendingStockOperationStore.instance;

      // 1. Recover op1 from disk
      final recoveredOp1 = store.getPendingOperation(opId1);
      expect(recoveredOp1, isNotNull, reason: 'op1 must survive process restart');
      // When recovered from disk after process died while in_flight, status is promoted to outcome_uncertain
      expect(recoveredOp1!.status, 'outcome_uncertain',
          reason: 'In-flight op must become outcome_uncertain on restart');
      expect(recoveredOp1.quantityDelta, 10);
      expect(recoveredOp1.variantId, testVarId1);

      // 2. Resolve op1 as confirmed posted
      await store.markResolved(opId1, isReplay: false, details: 'Server confirmed in Worker B');
      final resolvedOp1 = store.getPendingOperation(opId1);
      expect(resolvedOp1!.status, 'confirmed_posted');

      // 3. Stage a second operation op2 while op1 remains resolved
      final op2 = PendingStockOperation(
        operationId: opId2,
        businessId: testBizId,
        userId: testUserId,
        locationId: testLocId,
        variantId: testVarId2,
        sku: 'SKU-COLD-02',
        productName: 'Cold Restart Pants',
        variantTitle: 'Size 32 / Black',
        quantityDelta: -4,
        expectedCurrentQty: 10,
        reason: 'Damaged item removal',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );

      await store.recordInFlight(op2);

      // Verify both exist simultaneously without mutual corruption
      expect(store.getPendingOperation(opId1)!.status, 'confirmed_posted');
      expect(store.getPendingOperation(opId2)!.status, 'in_flight');

      debugPrint('[WORKER B SUCCESS] Recovered op1, marked resolved, staged op2 in_flight.');
    });

    test('Worker C: Multi-process durability, isolation, and corruption recovery', () async {
      // Worker C is launched in a third brand-new OS process
      final store = PendingStockOperationStore.instance;

      // 1. Verify op1 and op2 survived process death of Worker B
      final recoveredOp1 = store.getPendingOperation(opId1);
      final recoveredOp2 = store.getPendingOperation(opId2);

      expect(recoveredOp1, isNotNull);
      expect(recoveredOp1!.status, 'confirmed_posted');
      expect(recoveredOp1.quantityDelta, 10);

      expect(recoveredOp2, isNotNull);
      expect(recoveredOp2!.status, 'outcome_uncertain',
          reason: 'op2 died while in_flight in Worker B, must recover as outcome_uncertain');
      expect(recoveredOp2.quantityDelta, -4);

      // 2. Resolving op2 does not touch op1
      await store.markResolved(opId2, isReplay: true, details: 'Replay match');
      expect(store.getPendingOperation(opId1)!.status, 'confirmed_posted');
      expect(store.getPendingOperation(opId2)!.status, 'confirmed_previously_posted');

      // 3. Multi-tenant boundary verification: rival business cannot see our operations
      final rivalUnresolved = store.getAllUnresolved(businessId: rivalBizId, userId: 'rival_user');
      expect(rivalUnresolved, isEmpty, reason: 'Rival business must not see any pending operations');

      final rivalByVariant = store.getUnresolvedForVariant(
        businessId: rivalBizId,
        userId: 'rival_user',
        locationId: testLocId,
        variantId: testVarId1,
      );
      expect(rivalByVariant, isEmpty);

      // 4. Intent matching check
      final matchedIntent = store.findMatchingExactIntent(
        businessId: testBizId,
        userId: testUserId,
        locationId: testLocId,
        variantId: testVarId1,
        delta: 10,
        reason: 'Restock shipment',
      );
      expect(matchedIntent, isNull);

      debugPrint('[WORKER C SUCCESS] Multi-process durability and multi-tenant isolation verified.');
    });

    test('Worker D: Atomic disk write and corrupted storage recovery', () async {
      final store = PendingStockOperationStore.instance;

      // 1. Stage an operation and save, which produces both target file and .bak
      const opIdCorrupt = '00000004-aaaa-4000-a000-000000000099';
      await store.recordInFlight(PendingStockOperation(
        operationId: opIdCorrupt,
        businessId: testBizId,
        userId: testUserId,
        locationId: testLocId,
        variantId: testVarId1,
        quantityDelta: 5,
        expectedCurrentQty: 10,
        reason: 'Corruption resilience test',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      ));

      // Trigger another save so .bak is created with opIdCorrupt
      await store.markUncertain(opIdCorrupt, error: 'Simulated disconnect');

      // 2. Corrupt the primary file by writing truncated/malformed JSON
      String? storagePath;
      if (Platform.isWindows) {
        final appData = Platform.environment['APPDATA'];
        if (appData != null) {
          storagePath = '$appData\\ThreadStock\\pending_stock_operations.json';
        }
      }
      storagePath ??= 'config/pending_stock_operations.json';

      final primaryFile = File(storagePath);
      expect(primaryFile.existsSync(), isTrue);

      // Inject corruption
      primaryFile.writeAsStringSync('{"malformed_json_corrupted": [unclosed_bracket');

      // 3. Simulate process restart: store must fall back to .bak without crashing or losing data
      store.simulateProcessRestart();

      final recovered = store.getPendingOperation(opIdCorrupt);
      expect(recovered, isNotNull,
          reason: 'Corrupted primary file must automatically recover from .bak backup');
      expect(recovered!.quantityDelta, 5);

      debugPrint('[WORKER D SUCCESS] Corrupted primary storage gracefully recovered from .bak backup.');
    });
  });
}
