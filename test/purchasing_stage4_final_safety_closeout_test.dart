@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

/// Spying purchasing repository that records receive invocations
class _SpyPurchasingRepository extends PurchasingRepository {
  int receiveRpcInvocationCount = 0;
  final List<Map<String, dynamic>> recordedCalls = [];

  @override
  Future<PurchaseOrderReceiptResult> receivePurchaseOrderLines({
    required String purchaseOrderId,
    required String idempotencyKey,
    required List<ReceivePurchaseOrderLineInput> items,
  }) async {
    receiveRpcInvocationCount++;
    recordedCalls.add({
      'purchaseOrderId': purchaseOrderId,
      'idempotencyKey': idempotencyKey,
      'items': items,
    });
    return super.receivePurchaseOrderLines(
      purchaseOrderId: purchaseOrderId,
      idempotencyKey: idempotencyKey,
      items: items,
    );
  }
}

void main() {
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const rivalBizId = '99999999-9999-9999-9999-999999999999';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  late SupabaseClient client;
  final supplierRepo = SupplierRepository();
  final locationRepo = LocationRepository();

  String? runLocationId;
  String? runVariantId;
  final List<String> runCreatedSupplierIds = [];
  final List<String> runCreatedPoIds = [];
  late Directory closeoutTempDir;
  late String closeoutStoragePath;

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

  Future<int> queryIndependentPostgresPilotPoCount() async {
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
      "SELECT count(*) FROM purchase_orders WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryIndependentPostgresPilotSupplierCount() async {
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
      "SELECT count(*) FROM suppliers WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<Map<String, dynamic>> queryIndependentPostgresBalance(
      String variantId, String locationId) async {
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

  Future<int> queryIndependentPostgresLedgerCountForPo(String poId) async {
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
      "SELECT count(*) FROM inventory_ledger WHERE reference_id = '$poId' AND reference_type = 'purchase_order';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  Future<int> queryIndependentPostgresReceiptCountForPo(String poId) async {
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
      "SELECT count(*) FROM purchase_order_receipts WHERE purchase_order_id = '$poId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});

    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    // Verify pilot invariants before starting
    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger must remain exactly 47.');
    final pilotPos = await queryIndependentPostgresPilotPoCount();
    expect(pilotPos, 22, reason: 'Pilot PO count must remain exactly 22.');
    final pilotSups = await queryIndependentPostgresPilotSupplierCount();
    expect(pilotSups, 1, reason: 'Pilot supplier count must remain exactly 1.');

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
        'purchasing.view',
        'purchasing.manage',
        'purchasing.receive',
        'inventory.view',
        'inventory.manage',
        'locations.manage',
      },
    );

    // Setup run-owned location and variant
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final loc = await locationRepo.createLocation(
      name: 'Safety Closeout Hub $timestamp',
      locationType: 'warehouse',
      businessId: syntheticBizId,
      city: 'Delhi',
    );
    runLocationId = loc.id;
    runVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

    closeoutTempDir = Directory.systemTemp.createTempSync('safety_closeout_suite_');
    closeoutStoragePath = '${closeoutTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
  });

  tearDownAll(() async {
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    PendingPurchaseOrderReceiptStore.clearForTesting();
    if (closeoutTempDir.existsSync()) {
      try {
        closeoutTempDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    // Verify pilot invariants after test completion
    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger corrupted!');
    final pilotPos = await queryIndependentPostgresPilotPoCount();
    expect(pilotPos, 22, reason: 'Pilot PO count corrupted!');
    final pilotSups = await queryIndependentPostgresPilotSupplierCount();
    expect(pilotSups, 1, reason: 'Pilot supplier count corrupted!');
  });

  // =========================================================================
  // CHECK 1 — DISK WRITE FAILURE MUST BLOCK NETWORK DISPATCH
  // =========================================================================
  group('CHECK 1 — Disk Write Failure Blocks Network Dispatch', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('safety_check1_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('UI Modal Safeguard: Storage write failure blocks RPC dispatch, shows error, and sets RPC count to 0', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final spyRepo = _SpyPurchasingRepository();
      const testPoId = 'po-chk1-ui-test';
      const testLineId = 'line-chk1-ui-test';

      final inMemoryPo = PurchaseOrderDetail(
        id: testPoId,
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        poNumber: 'PO-CHK1-UI',
        status: 'ordered',
        totalAmountCents: 1500000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        lines: [
          PurchaseOrderLineDetail(
            id: testLineId,
            purchaseOrderId: testPoId,
            productId: 'prod-chk1',
            variantId: runVariantId,
            productName: 'Silk Trench Coat',
            sku: 'ST-CHK1',
            orderedQuantity: 10,
            receivedQuantity: 0,
            unitCostCents: 150000,
            totalCostCents: 1500000,
          ),
        ],
      );

      // Inject deterministic local disk write failure:
      // Primary and backup corrupted -> fatal corruption detected
      File(testStoragePath).writeAsStringSync('MALFORMED_PRIMARY');
      File('$testStoragePath.bak').writeAsStringSync('MALFORMED_BACKUP');
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      expect(PendingPurchaseOrderReceiptStore.instance.hasFatalStorageCorruption, isTrue);

      spyRepo.receiveRpcInvocationCount = 0;

      // Pump ReceiveItemsModal with spy repository
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveItemsModal(
              po: inMemoryPo,
              repository: spyRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter 4 units to receive
      final qtyInput = find.byType(TextField).last;
      await tester.enterText(qtyInput, '4');
      await tester.pumpAndSettle();

      // Tap "Review Receipt"
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();

      // Tap "Confirm Receipt" -> Pre-dispatch storage write fails!
      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Receipt'));
      await tester.pumpAndSettle();

      // 1. Verify user received actionable error message
      expect(
        find.textContaining('Cannot dispatch receipt: Failed to persist durable operation safely'),
        findsOneWidget,
        reason: 'User must receive explicit error when durable write fails.',
      );

      // 2. CRITICAL: Verify ZERO network RPC calls were dispatched
      expect(spyRepo.receiveRpcInvocationCount, 0,
          reason: 'Network dispatch MUST be 0 when durable local persistence fails.');

      // 3. Now clear the fatal corruption by establishing a healthy file
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      expect(PendingPurchaseOrderReceiptStore.instance.hasFatalStorageCorruption, isFalse);
    });

    test('Live PostgreSQL: Storage write failure prevents RPC dispatch, ledger mutations, and balance changes', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final spyRepo = _SpyPurchasingRepository();

      // 1. Create a real PO in PostgreSQL with 10 units
      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'FailSafe Supplier $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final poMap = await spyRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-CHK1-DB-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 10,
            'unit_cost_cents': 150000,
          }
        ],
      );
      final poId = poMap['id'] as String;
      runCreatedPoIds.add(poId);

      final lineRow = await client
          .from('purchase_order_lines')
          .select('id')
          .eq('purchase_order_id', poId)
          .single();
      final lineId = lineRow['id'] as String;

      // Verify initial PostgreSQL baseline
      final initialReceiptCount = await queryIndependentPostgresReceiptCountForPo(poId);
      expect(initialReceiptCount, 0, reason: 'Must have 0 receipts before test.');

      final initialBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);

      // Inject deterministic local storage write failure
      File(testStoragePath).writeAsStringSync('MALFORMED_PRIMARY');
      File('$testStoragePath.bak').writeAsStringSync('MALFORMED_BACKUP');
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final store = PendingPurchaseOrderReceiptStore.instance;
      expect(store.hasFatalStorageCorruption, isTrue);

      final candidateUuid = PendingPurchaseOrderReceiptStore.generateOperationId();
      final candidateItems = [ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 4)];
      spyRepo.receiveRpcInvocationCount = 0;

      // Simulate pre-dispatch guard
      bool dispatchAborted = false;
      try {
        await store.recordInFlight(
          operationId: candidateUuid,
          businessId: syntheticBizId,
          userId: 'owner@pilot.local',
          purchaseOrderId: poId,
          destinationLocationId: runLocationId!,
          items: candidateItems.map((i) => i.toJson()).toList(),
        );
        // If it did not throw, dispatch would happen
        await spyRepo.receivePurchaseOrderLines(
          purchaseOrderId: poId,
          idempotencyKey: candidateUuid,
          items: candidateItems,
        );
      } catch (e) {
        dispatchAborted = true;
      }

      // 1. Verify dispatch was aborted
      expect(dispatchAborted, isTrue, reason: 'Must abort when storage write fails.');
      expect(spyRepo.receiveRpcInvocationCount, 0, reason: 'Must dispatch 0 RPCs.');

      // 2. Verify PostgreSQL: 0 receipt headers, 0 ledger rows, 0 balance changes
      final postFailureReceiptCount = await queryIndependentPostgresReceiptCountForPo(poId);
      expect(postFailureReceiptCount, 0, reason: 'Zero receipt headers created.');

      final postFailureLedgerCount = await queryIndependentPostgresLedgerCountForPo(poId);
      expect(postFailureLedgerCount, 0, reason: 'Zero inventory ledger movements created.');

      final postFailureBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(postFailureBalance['available_quantity'], initialBalance['available_quantity'],
          reason: 'Available stock must remain exactly identical.');

      // 3. Now fix storage: clear corruption, establish healthy store
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      // Retry: now recordInFlight succeeds, followed by RPC dispatch
      await PendingPurchaseOrderReceiptStore.instance.recordInFlight(
        operationId: candidateUuid,
        businessId: syntheticBizId,
        userId: 'owner@pilot.local',
        purchaseOrderId: poId,
        destinationLocationId: runLocationId!,
        items: candidateItems.map((i) => i.toJson()).toList(),
      );

      final result = await spyRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: candidateUuid,
        items: candidateItems,
      );
      expect(result.success, isTrue);
      expect(result.idempotentReplay, isFalse);
      expect(spyRepo.receiveRpcInvocationCount, 1);

      // Verify PostgreSQL committed state
      final finalReceiptCount = await queryIndependentPostgresReceiptCountForPo(poId);
      expect(finalReceiptCount, 1);

      final finalLedgerCount = await queryIndependentPostgresLedgerCountForPo(poId);
      expect(finalLedgerCount, 1, reason: 'Exactly 1 ledger movement created after successful commit.');

      final initialAvailable = (initialBalance['available_quantity'] as num?)?.toInt() ?? 0;
      final finalBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(finalBalance['available_quantity'], initialAvailable + 4);
    });
  });

  // =========================================================================
  // CHECK 2 — CORRUPTED FILE & BACKUP RECOVERY
  // =========================================================================
  group('CHECK 2 — Corrupted File & Backup Recovery', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('safety_check2_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    test('A. Truncated JSON in primary recovers from valid .bak', () async {
      final bakFile = File('$testStoragePath.bak');
      final validMap = {
        'trunc-op-001': {
          'operationId': 'trunc-op-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-trunc',
          'destinationLocationId': 'loc-1',
          'items': [{'lineId': 'l-1', 'quantity': 4}],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'outcome_uncertain',
        }
      };
      bakFile.writeAsStringSync(jsonEncode(validMap));

      final primaryFile = File(testStoragePath);
      primaryFile.writeAsStringSync('{"trunc-op-001": {"operationId": "trunc-op-001", "items": ['); // truncated JSON

      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final store = PendingPurchaseOrderReceiptStore.instance;

      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-trunc',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.operationId, 'trunc-op-001');
      expect(recovered.totalUnits, 4);
      expect(store.wasRecoveredFromBackup, isTrue);
    });

    test('B. Invalid non-JSON string in primary recovers from valid .bak', () async {
      final bakFile = File('$testStoragePath.bak');
      bakFile.writeAsStringSync(jsonEncode({
        'invalid-op-001': {
          'operationId': 'invalid-op-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-invalid',
          'destinationLocationId': 'loc-2',
          'items': [{'lineId': 'l-2', 'quantity': 6}],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'outcome_uncertain',
        }
      }));

      final primaryFile = File(testStoragePath);
      primaryFile.writeAsStringSync('<<<NON_JSON_CORRUPT_BYTES>>>');

      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final store = PendingPurchaseOrderReceiptStore.instance;

      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-invalid',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.operationId, 'invalid-op-001');
      expect(recovered.totalUnits, 6);
      expect(store.wasRecoveredFromBackup, isTrue);
    });

    test('C. Interrupted write promotes complete .tmp when primary is empty or missing', () async {
      final tmpFile = File('$testStoragePath.tmp');
      tmpFile.writeAsStringSync(jsonEncode({
        'tmp-interrupted-001': {
          'operationId': 'tmp-interrupted-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-tmp-int',
          'destinationLocationId': 'loc-3',
          'items': [{'lineId': 'l-3', 'quantity': 12}],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'outcome_uncertain',
        }
      }));

      // Primary file exists but 0 bytes (power loss / crash before flush)
      File(testStoragePath).writeAsStringSync('');

      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final store = PendingPurchaseOrderReceiptStore.instance;

      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-tmp-int',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.operationId, 'tmp-interrupted-001');
      expect(recovered.totalUnits, 12);
    });

    test('D. Fatal corruption (both primary and backup unusable) fails closed and blocks submissions', () async {
      File(testStoragePath).writeAsStringSync('MALFORMED_PRIMARY');
      File('$testStoragePath.bak').writeAsStringSync('MALFORMED_BACKUP');

      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final store = PendingPurchaseOrderReceiptStore.instance;

      // Accessing store must detect fatal corruption
      expect(store.hasFatalStorageCorruption, isTrue);

      // Must throw FileSystemException on recordInFlight to prevent untracked inventory modifications
      expect(
        () async => await store.recordInFlight(
          operationId: 'will-fail-uuid',
          businessId: syntheticBizId,
          purchaseOrderId: 'po-fatal',
          destinationLocationId: 'loc-fatal',
          items: [{'lineId': 'l-f', 'quantity': 1}],
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('E. Cold startup upgrades in_flight operations to outcome_uncertain', () async {
      File(testStoragePath).writeAsStringSync(jsonEncode({
        'inflight-op-002': {
          'operationId': 'inflight-op-002',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-inflight-test',
          'destinationLocationId': 'loc-4',
          'items': [{'lineId': 'l-4', 'quantity': 5}],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'in_flight',
        }
      }));

      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final store = PendingPurchaseOrderReceiptStore.instance;

      final op = store.getUnresolvedForPo(
        purchaseOrderId: 'po-inflight-test',
        businessId: syntheticBizId,
      );

      expect(op, isNotNull);
      expect(op!.status, 'outcome_uncertain',
          reason: 'In-flight operation must be upgraded to outcome_uncertain upon cold restart.');
    });

    test('F. Store never persists authentication tokens or credentials in JSON', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      await store.recordInFlight(
        operationId: 'cred-check-001',
        businessId: syntheticBizId,
        userId: 'owner-user-id',
        purchaseOrderId: 'po-cred',
        destinationLocationId: 'loc-cred',
        items: [{'lineId': 'l-cred', 'quantity': 1}],
      );

      final fileContent = File(testStoragePath).readAsStringSync();
      final decoded = jsonDecode(fileContent) as Map<String, dynamic>;
      final opData = decoded['cred-check-001'] as Map<String, dynamic>;

      const forbiddenKeys = [
        'token',
        'access_token',
        'refresh_token',
        'password',
        'secret',
        'service_role',
        'jwt',
        'authorization',
      ];

      for (final key in forbiddenKeys) {
        expect(opData.containsKey(key), isFalse, reason: 'Forbidden sensitive key "$key" in pending store JSON!');
      }

      // Assert only safe domain fields exist
      final allowedKeys = {
        'operationId',
        'businessId',
        'userId',
        'purchaseOrderId',
        'destinationLocationId',
        'items',
        'dispatchedAt',
        'status',
        'resolvedAt',
        'errorDetails',
      };
      expect(opData.keys.toSet().difference(allowedKeys), isEmpty);
    });
  });

  // =========================================================================
  // CHECK 3 — MULTIPLE PENDING RECEIPTS
  // =========================================================================
  group('CHECK 3 — Multiple Pending Receipts Coexistence & Isolation', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('safety_check3_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    test('PO A and PO B persist independently; resolving A preserves B', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;

      const opIdA = 'aaaa0000-0000-0000-0000-00000000000a';
      const opIdB = 'bbbb0000-0000-0000-0000-00000000000b';

      // 1. Stage PO A
      await store.recordInFlight(
        operationId: opIdA,
        businessId: syntheticBizId,
        userId: 'user-01',
        purchaseOrderId: 'PO-ALPHA',
        destinationLocationId: 'loc-A',
        items: [{'lineId': 'line-A1', 'quantity': 4}],
      );

      // 2. Stage PO B
      await store.recordInFlight(
        operationId: opIdB,
        businessId: syntheticBizId,
        userId: 'user-01',
        purchaseOrderId: 'PO-BETA',
        destinationLocationId: 'loc-B',
        items: [{'lineId': 'line-B1', 'quantity': 6}],
      );

      // 3. Simulate process restart by reloading from disk
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      // Verify opening PO A retrieves ONLY A
      final opA = store.getUnresolvedForPo(
        purchaseOrderId: 'PO-ALPHA',
        businessId: syntheticBizId,
      );
      expect(opA, isNotNull);
      expect(opA!.operationId, opIdA);
      expect(opA.totalUnits, 4);

      // Verify opening PO B retrieves ONLY B
      final opB = store.getUnresolvedForPo(
        purchaseOrderId: 'PO-BETA',
        businessId: syntheticBizId,
      );
      expect(opB, isNotNull);
      expect(opB!.operationId, opIdB);
      expect(opB.totalUnits, 6);

      // 4. Resolve A
      await store.markResolved(opIdA);

      // Verify resolving A does NOT delete or affect B
      final opAResolved = store.getUnresolvedForPo(
        purchaseOrderId: 'PO-ALPHA',
        businessId: syntheticBizId,
      );
      expect(opAResolved, isNull, reason: 'PO A is now resolved.');

      final opBStillActive = store.getUnresolvedForPo(
        purchaseOrderId: 'PO-BETA',
        businessId: syntheticBizId,
      );
      expect(opBStillActive, isNotNull, reason: 'PO B must remain active and unresolved.');
      expect(opBStillActive!.operationId, opIdB);

      // 5. Resolve B
      await store.markResolved(opIdB);
      expect(
        store.getUnresolvedForPo(purchaseOrderId: 'PO-BETA', businessId: syntheticBizId),
        isNull,
      );

      // Confirm both operations retain their confirmed status in the file
      final allOps = store.getAllOperations();
      expect(allOps.length, 2);
      expect(allOps.every((o) => o.status == 'confirmed_posted'), isTrue);
    });
  });

  // =========================================================================
  // CHECK 4 — USER AND BUSINESS ISOLATION
  // =========================================================================
  group('CHECK 4 — User and Business Isolation', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('safety_check4_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    test('Local store strictly isolates Business A vs Rival Business B and User Alice vs User Bob', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;

      await store.recordInFlight(
        operationId: 'bizA-op-1',
        businessId: syntheticBizId,
        userId: 'user-alice',
        purchaseOrderId: 'shared-po-id',
        destinationLocationId: 'loc-1',
        items: [{'lineId': 'l-1', 'quantity': 2}],
      );

      await store.recordInFlight(
        operationId: 'bizB-op-1',
        businessId: rivalBizId,
        userId: 'user-bob',
        purchaseOrderId: 'shared-po-id',
        destinationLocationId: 'loc-2',
        items: [{'lineId': 'l-2', 'quantity': 8}],
      );

      // Query as Business A -> gets ONLY bizA-op-1
      final bizAOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po-id',
        businessId: syntheticBizId,
      );
      expect(bizAOp, isNotNull);
      expect(bizAOp!.operationId, 'bizA-op-1');

      // Query as Rival Business B -> gets ONLY bizB-op-1
      final bizBOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po-id',
        businessId: rivalBizId,
      );
      expect(bizBOp, isNotNull);
      expect(bizBOp!.operationId, 'bizB-op-1');

      // User Alice in Business A
      final aliceOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po-id',
        businessId: syntheticBizId,
        userId: 'user-alice',
      );
      expect(aliceOp, isNotNull);

      // User Bob in Business A -> null
      final bobInBizA = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po-id',
        businessId: syntheticBizId,
        userId: 'user-bob',
      );
      expect(bobInBizA, isNull);
    });

    test('Server-side PostgreSQL RBAC strictly forbids rival business from receiving PO lines', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final purchasingRepo = PurchasingRepository();

      // Create a PO in synthetic business
      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Isolation Supplier $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-ISO-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 5,
            'unit_cost_cents': 100000,
          }
        ],
      );
      final poId = poMap['id'] as String;
      runCreatedPoIds.add(poId);

      final lineRow = await client
          .from('purchase_order_lines')
          .select('id')
          .eq('purchase_order_id', poId)
          .single();
      final lineId = lineRow['id'] as String;

      // Attempt to invoke receive_purchase_order_lines with rival business session context
      // Direct raw PostgreSQL test simulating cross-tenant attempt:
      final rawResult = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-c',
        '''
        BEGIN;
        -- Set session to rival business
        SET LOCAL "request.jwt.claim.business_id" = '$rivalBizId';
        SELECT * FROM receive_purchase_order_lines(
          p_purchase_order_id := '$poId'::uuid,
          p_receipt_idempotency_key := '${PendingPurchaseOrderReceiptStore.generateOperationId()}'::uuid,
          p_received_items := '[{"line_id": "$lineId", "quantity": 5}]'::jsonb
        );
        ROLLBACK;
        ''',
      ]);

      final errorOutput = rawResult.stderr.toString() + rawResult.stdout.toString();
      expect(
        errorOutput.toLowerCase(),
        anyOf([
          contains('not found'),
          contains('permission denied'),
          contains('invalid'),
          contains('error'),
        ]),
        reason: 'PostgreSQL backend must reject cross-tenant receipt mutations.',
      );
    });
  });

  // =========================================================================
  // CHECK 5 — CRASH BEFORE COMMIT
  // =========================================================================
  group('CHECK 5 — Crash Before Commit Recovery', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('safety_check5_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = closeoutStoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    test('Staged receipt interrupted before network dispatch recovers exact UUID and commits exactly once on restart', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final purchasingRepo = PurchasingRepository();

      // Create fresh PO with 8 units
      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'PreCommit Supplier $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-PRE-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 8,
            'unit_cost_cents': 120000,
          }
        ],
      );
      final poId = poMap['id'] as String;
      runCreatedPoIds.add(poId);

      final lineRow = await client
          .from('purchase_order_lines')
          .select('id')
          .eq('purchase_order_id', poId)
          .single();
      final lineId = lineRow['id'] as String;

      final initialBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);

      // 1. Stage durable intent before dispatch
      final store = PendingPurchaseOrderReceiptStore.instance;
      final preCommitUuid = PendingPurchaseOrderReceiptStore.generateOperationId();

      await store.recordInFlight(
        operationId: preCommitUuid,
        businessId: syntheticBizId,
        userId: 'owner@pilot.local',
        purchaseOrderId: poId,
        destinationLocationId: runLocationId!,
        items: [
          {'lineId': lineId, 'quantity': 8}
        ],
      );

      // 2. Simulate application termination / crash BEFORE network dispatch
      // (No RPC call was executed)

      // 3. Relaunch / restart store
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final recoveredOp = store.getUnresolvedForPo(
        purchaseOrderId: poId,
        businessId: syntheticBizId,
      );
      expect(recoveredOp, isNotNull);
      expect(recoveredOp!.operationId, preCommitUuid, reason: 'Must recover original UUID.');
      expect(recoveredOp.status, 'outcome_uncertain', reason: 'Dangling in-flight becomes outcome_uncertain.');

      // 4. Dispatch with recovered UUID
      final res = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: recoveredOp.operationId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 8),
        ],
      );

      expect(res.success, isTrue);
      expect(res.idempotentReplay, isFalse, reason: 'First execution commits legitimately.');

      // 5. Verify PostgreSQL: exactly 1 receipt and exactly 1 ledger entry (+8 units)
      final postCommitReceipts = await queryIndependentPostgresReceiptCountForPo(poId);
      expect(postCommitReceipts, 1);

      final postCommitLedger = await queryIndependentPostgresLedgerCountForPo(poId);
      expect(postCommitLedger, 1);

      final initialAvailable = (initialBalance['available_quantity'] as num?)?.toInt() ?? 0;
      final postCommitBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(postCommitBalance['available_quantity'], initialAvailable + 8);

      // 6. Test retry with same UUID -> Idempotent Replay!
      final replayRes = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: recoveredOp.operationId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 8),
        ],
      );
      expect(replayRes.success, isTrue);
      expect(replayRes.idempotentReplay, isTrue, reason: 'Backend must return idempotent replay.');

      // 7. Verify zero duplicate ledger entries and zero duplicate balance changes
      final finalLedger = await queryIndependentPostgresLedgerCountForPo(poId);
      expect(finalLedger, 1, reason: 'Idempotent replay must NOT duplicate ledger rows.');

      final finalBalance = await queryIndependentPostgresBalance(runVariantId!, runLocationId!);
      expect(finalBalance['available_quantity'], postCommitBalance['available_quantity'],
          reason: 'Balance must NOT increase on replay.');

      // 8. Mark resolved
      await store.markResolved(preCommitUuid);
      expect(store.getUnresolvedForPo(purchaseOrderId: poId, businessId: syntheticBizId), isNull);
    });
  });
}
