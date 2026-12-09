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
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';

class _CustomHttpClient implements HttpClient {
  final HttpClient _inner;
  _CustomHttpClient(this._inner);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _inner.openUrl(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  noSuchMethod(Invocation invocation) => invocation.memberName;
}

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _CustomHttpClient(super.createHttpClient(context));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String protectedPilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const String testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';
  const String testLocationId = 'bbbb9999-cccc-dddd-eeee-179198600006';
  const String testVariantId = 'cccc9999-dddd-eeee-ffff-179198600006';

  late Directory tempStorageDir;

  setUpAll(() async {
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    tempStorageDir = Directory.systemTemp.createTempSync('threadstock_stage5_test_');
    PendingStockOperationStore.customStorageFilePathForTesting =
        '${tempStorageDir.path}${Platform.pathSeparator}pending_stock_operations.json';

    await AppEnvironment.initializeSupabase();

    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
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
  });

  tearDownAll(() async {
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    try {
      if (tempStorageDir.existsSync()) {
        tempStorageDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    PendingStockOperationStore.clearForTesting();
  });

  // ===========================================================================
  // CHECK 4: DURABLE CLIENT OPERATION RECOVERY TESTS
  // ===========================================================================
  group('STAGE 5: Damaged Stock Durable Operation Recovery', () {
    test('1. Pre-dispatch UUID generation and durable persistence', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      expect(opId, matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));

      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 5,
        expectedCurrentQty: 10,
        reason: 'Fabric flaw',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final retrieved = PendingStockOperationStore.instance.getPendingOperation(opId);
      expect(retrieved, isNotNull);
      expect(retrieved!.operationId, equals(opId));
      expect(retrieved.status, equals('in_flight'));
      expect(retrieved.operationCategory, equals('damaged_stock'));
      expect(retrieved.adjustmentType, equals('mark_damaged'));
    });

    test('2. Exact intent matching finds existing unresolved damaged operation', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 3,
        expectedCurrentQty: 12,
        reason: 'Broken zipper',
        adjustmentType: 'write_off',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);
      await PendingStockOperationStore.instance.markUncertain(opId, error: 'Connection reset');

      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'write_off',
        quantity: 3,
        reason: 'Broken zipper',
      );

      expect(matched, isNotNull);
      expect(matched!.operationId, equals(opId));
      expect(matched.status, equals('outcome_uncertain'));
    });

    test('3. Category isolation: damaged stock and adjustment intents do not collide', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final damagedOp = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 4,
        expectedCurrentQty: 10,
        reason: 'Transit tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(damagedOp);

      // Attempting to match as a standard stock adjustment must return null
      final standardMatch = PendingStockOperationStore.instance.findMatchingExactIntent(
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        delta: 4,
        reason: 'Transit tear',
      );
      expect(standardMatch, isNull, reason: 'Damaged stock must not match standard stock adjustment');

      // Matching as damaged stock must succeed
      final damagedMatch = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 4,
        reason: 'Transit tear',
      );
      expect(damagedMatch, isNotNull);
      expect(damagedMatch!.operationId, equals(opId));
    });

    test('4. Windows process restart recovery preserves unresolved damaged operations', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-restart',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Water damage',
        adjustmentType: 'restore_sellable',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      // Simulate native Windows cold restart
      PendingStockOperationStore.instance.simulateProcessRestart();

      final recovered = PendingStockOperationStore.instance.getPendingOperation(opId);
      expect(recovered, isNotNull);
      expect(recovered!.operationId, equals(opId));
      // In-flight operations transition to outcome_uncertain on cold restart
      expect(recovered.status, equals('outcome_uncertain'));
      expect(recovered.operationCategory, equals('damaged_stock'));
      expect(recovered.adjustmentType, equals('restore_sellable'));
      expect(recovered.quantityDelta, equals(2));
    });

    test('5. Multi-tenant isolation: operations of business A not visible to business B', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 1,
        expectedCurrentQty: 10,
        reason: 'Stained',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final rivalOps = PendingStockOperationStore.instance
          .getUnresolvedForDamagedStock('rival-biz-999');
      expect(rivalOps, isEmpty);

      final matchingRival = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: 'rival-biz-999',
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 1,
        reason: 'Stained',
      );
      expect(matchingRival, isNull);
    });

    test('6. Definite rejection marks operation rejected and clears unresolved state', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-1',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 9999,
        expectedCurrentQty: 10,
        reason: 'Over-quarantine',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);
      await PendingStockOperationStore.instance.markRejected(opId, error: 'PostgreSQL 22003: Insufficient stock');

      final opAfter = PendingStockOperationStore.instance.getPendingOperation(opId);
      expect(opAfter, isNotNull);
      expect(opAfter!.status, equals('definitely_rejected'));
      expect(opAfter.isUnresolved, isFalse);

      final unresolved = PendingStockOperationStore.instance
          .getUnresolvedForDamagedStock(testBusinessId);
      expect(unresolved, isEmpty);
    });
    test('7. recordDamagedStock throws ArgumentError if idempotencyKey is empty or blank', () async {
      final repo = InventoryRepository(client: Supabase.instance.client);
      expect(
        () => repo.recordDamagedStock(
          locationId: testLocationId,
          variantId: testVariantId,
          action: 'mark_damaged',
          quantity: 1,
          reason: 'Test',
          idempotencyKey: '',
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(
        () => repo.recordDamagedStock(
          locationId: testLocationId,
          variantId: testVariantId,
          action: 'mark_damaged',
          quantity: 1,
          reason: 'Test',
          idempotencyKey: '   ',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  // ===========================================================================
  // CHECK 5: INTENT NORMALIZATION & MATERIAL FIELD COMPATIBILITY TESTS
  // ===========================================================================
  group('STAGE 5: Unified Normalization & Material Intent Compatibility', () {
    test('A. Replay succeeds when intent is identical', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        referenceId: 'REF-001',
        notes: 'Inspected by QA',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Fabric Tear',
        referenceType: 'damaged_stock',
        referenceId: 'REF-001',
        notes: 'Inspected by QA',
      );

      expect(matched, isNotNull);
      expect(matched!.operationId, equals(opId));
    });

    test('B. Reason casing and surrounding whitespace match normalized policy', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        notes: 'Inspection Note',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      // Whitespace and capitalization differs
      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: '   fabric tear   ',
        referenceType: 'DAMAGED_STOCK ',
        notes: '  inspection note  ',
      );

      expect(matched, isNotNull);
      expect(matched!.operationId, equals(opId));
    });

    test('C. Notes materially changed: does NOT match existing intent', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        notes: 'Original note A',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Fabric Tear',
        notes: 'Changed note B',
      );

      expect(matched, isNull, reason: 'Materially different notes must not match existing intent');
    });

    test('D. Reference type changed: does NOT match existing intent', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Fabric Tear',
        referenceType: 'quarantine',
      );

      expect(matched, isNull, reason: 'Changed referenceType must not match');
    });

    test('E. Reference ID changed: does NOT match existing intent', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceId: 'PO-100',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Fabric Tear',
        referenceId: 'PO-200',
      );

      expect(matched, isNull, reason: 'Changed referenceId must not match');
    });

    test('F. Quantity or action changed: does NOT match existing intent', () async {
      final opId = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opId,
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Fabric Tear',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );

      await PendingStockOperationStore.instance.recordInFlight(op);

      final matchedQty = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'mark_damaged',
        quantity: 3, // Different quantity
        reason: 'Fabric Tear',
      );
      expect(matchedQty, isNull);

      final matchedAction = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'user-norm',
        locationId: testLocationId,
        variantId: testVariantId,
        action: 'write_off', // Different action
        quantity: 2,
        reason: 'Fabric Tear',
      );
      expect(matchedAction, isNull);
    });
  });

  // ===========================================================================
  // CHECK 6: MIGRATION 065 SQL ARTIFACT & RUNNER INTEGRITY
  // ===========================================================================
  group('STAGE 5: Migration 065 SQL Proposal Validation', () {
    test('Migration 065 SQL file exists and contains all required security guards', () {
      final migrationFile = File('supabase/migrations/20261016000000_065_damaged_stock_idempotency_and_concurrency_repair.sql');
      expect(migrationFile.existsSync(), isTrue, reason: 'Migration 065 SQL file must be prepared');

      final sql = migrationFile.readAsStringSync();

      // Invariants check in prepared SQL
      expect(sql.contains('CREATE OR REPLACE FUNCTION public.record_damaged_stock(payload jsonb)'), isTrue);
      expect(sql.contains("IF auth.uid() IS NULL THEN"), isTrue);
      expect(sql.contains("RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';"), isTrue);
      expect(sql.contains("public.has_business_permission(v_business_id, 'inventory.adjust')"), isTrue);
      // Strictly inventory.adjust, must NOT broaden to inventory.manage
      expect(sql.contains("public.has_business_permission(v_business_id, 'inventory.manage')"), isFalse);
      expect(sql.contains("PERFORM public.require_location_access(v_business_id, v_location_id);"), isTrue);
      expect(sql.contains("v_event_type := 'damage';"), isTrue);
      expect(sql.contains("v_event_type := 'damage_restore';"), isTrue);
      expect(sql.contains("v_event_type := 'damage_writeoff';"), isTrue);
      expect(sql.contains("SET search_path TO 'pg_catalog', 'public', 'pg_temp'"), isTrue);
      expect(sql.contains("idempotency_key is required for damaged stock operations"), isTrue);
      expect(sql.contains("PERFORM pg_advisory_xact_lock(hashtext('idempotency:'"), isTrue);
      expect(sql.contains("PERFORM pg_advisory_xact_lock(hashtext('balance:'"), isTrue);
      expect(sql.contains("v_existing_op.id IS NOT NULL"), isTrue);
      expect(sql.contains("ERRCODE = 'PT409'"), isTrue);
      expect(sql.contains("'idempotent_replay', true"), isTrue);
      expect(sql.contains("'idempotent_replay', false"), isTrue);
      expect(sql.contains("idempotency_key,"), isTrue);
      // Unified normalization check in SQL
      expect(sql.contains("lower(trim(coalesce(v_existing_op.metadata->>'reason', ''))) <> lower(trim(coalesce(v_reason, '')))"), isTrue);
      expect(sql.contains("lower(trim(coalesce(v_existing_op.metadata->>'notes', ''))) <> lower(trim(coalesce(v_notes, '')))"), isTrue);
      expect(sql.contains("lower(trim(coalesce(v_existing_op.reference_type, 'damaged_stock'))) <> lower(trim(coalesce(v_reference_type, 'damaged_stock')))"), isTrue);
      expect(sql.contains("lower(trim(coalesce(v_existing_op.reference_id::text, ''))) <> lower(trim(coalesce(v_reference_id::text, '')))"), isTrue);
      expect(sql.contains("REVOKE ALL ON FUNCTION public.record_damaged_stock(jsonb) FROM PUBLIC, anon;"), isTrue);
      expect(sql.contains("GRANT EXECUTE ON FUNCTION public.record_damaged_stock(jsonb) TO authenticated;"), isTrue);
      expect(sql.contains("GRANT ALL ON FUNCTION public.record_damaged_stock(jsonb) TO service_role;"), isTrue);
    });

    test('Local migration runner apply_migration_065_local.ps1 exists and contains safety guards', () {
      final runnerFile = File('tool/apply_migration_065_local.ps1');
      expect(runnerFile.existsSync(), isTrue, reason: 'Runner script must be prepared');

      final script = runnerFile.readAsStringSync();
      expect(script.contains('[switch]\$Approve'), isTrue);
      expect(script.contains('supabase_db_threadstock'), isTrue);
      expect(script.contains('11111111-1111-1111-1111-111111111111'), isTrue);
      expect(script.contains('--single-transaction'), isTrue);
      expect(script.contains('NOTIFY pgrst'), isTrue);
    });
  });

  // ===========================================================================
  // CHECK 7: REGRESSION & HARD PILOT FIXTURE SAFEGUARDS
  // ===========================================================================
  group('STAGE 5: Regression & Fixture Safeguards', () {
    test('Protected pilot business ledger row count remains EXACTLY 47', () async {
      final sb = Supabase.instance.client;
      final countRes = await sb
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', protectedPilotBusinessId);

      expect(
        countRes.length,
        equals(47),
        reason: 'CRITICAL INVARIANT: Pilot business ledger must never be altered (must stay 47 rows)',
      );
    });

    test('Migration 064 stock adjustment idempotency remains fully operational', () async {
      final sb = Supabase.instance.client;
      final repo = InventoryRepository(client: sb);

      final locRows = await sb
          .from('locations')
          .select('id')
          .eq('business_id', testBusinessId)
          .eq('status', 'active')
          .limit(1);
      expect(locRows.isNotEmpty, isTrue);
      final realLocId = locRows.first['id'] as String;

      final varRows = await sb
          .from('product_variants')
          .select('id, products!inner(business_id)')
          .eq('products.business_id', testBusinessId)
          .limit(1);
      expect(varRows.isNotEmpty, isTrue);
      final realVarId = varRows.first['id'] as String;

      final uniqueKey = PendingStockOperationStore.generateOperationId();

      // Submit stock adjustment with stable key
      final res1 = await repo.adjustStock(
        businessId: testBusinessId,
        locationId: realLocId,
        variantId: realVarId,
        quantityDelta: 2,
        reason: 'Stage 5 Regression Check',
        idempotencyKey: uniqueKey,
      );
      expect(res1['success'], isTrue);

      // Replay with identical key must return idempotent replay without error
      final res2 = await repo.adjustStock(
        businessId: testBusinessId,
        locationId: realLocId,
        variantId: realVarId,
        quantityDelta: 2,
        reason: 'Stage 5 Regression Check',
        idempotencyKey: uniqueKey,
      );
      expect(res2['success'], isTrue);
      expect(res2['idempotent_replay'], isTrue);
    });
  });
}
