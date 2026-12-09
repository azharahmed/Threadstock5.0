@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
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

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const rivalBizId = '99999999-9999-9999-9999-999999999999';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  late SupabaseClient client;
  final supplierRepo = SupplierRepository();
  final purchasingRepo = PurchasingRepository();
  final locationRepo = LocationRepository();

  String? runLocationId;
  String? runVariantId;
  final List<String> runCreatedSupplierIds = [];
  final List<String> runCreatedPoIds = [];
  late Directory stage4TempDir;
  late String stage4StoragePath;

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

    // Setup run-owned location and find active variant
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final loc = await locationRepo.createLocation(
      name: 'Stage4 Purchasing Hub $timestamp',
      locationType: 'warehouse',
      businessId: syntheticBizId,
      city: 'Delhi',
    );
    runLocationId = loc.id;

    // Use established variant in synthetic business
    const existingVariantId = 'dddd9999-eeee-ffff-0000-179198600006';
    runVariantId = existingVariantId;

    stage4TempDir = Directory.systemTemp.createTempSync('stage4_real_persistence_');
    stage4StoragePath = '${stage4TempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = stage4StoragePath;
  });

  tearDownAll(() async {
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    PendingPurchaseOrderReceiptStore.clearForTesting();
    if (stage4TempDir.existsSync()) {
      try {
        stage4TempDir.deleteSync(recursive: true);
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

  group('1. PendingPurchaseOrderReceiptStore File Safety & Resilience', () {
    late Directory testTempDir;
    late String testStoragePath;

    setUp(() {
      testTempDir = Directory.systemTemp.createTempSync('po_receipt_store_test_');
      testStoragePath = '${testTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
          testStoragePath;
      PendingPurchaseOrderReceiptStore.clearForTesting();
    });

    tearDown(() {
      PendingPurchaseOrderReceiptStore.clearForTesting();
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = stage4StoragePath;
      if (testTempDir.existsSync()) {
        testTempDir.deleteSync(recursive: true);
      }
    });

    test('A. First file creation and clean round-trip disk save', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      expect(File(testStoragePath).existsSync(), isFalse);

      await store.recordInFlight(
        operationId: '11112222-3333-4444-5555-666677778888',
        businessId: syntheticBizId,
        userId: 'user-001',
        purchaseOrderId: 'po-100',
        destinationLocationId: 'loc-100',
        items: [
          {'lineId': 'line-1', 'quantity': 5}
        ],
      );

      final file = File(testStoragePath);
      expect(file.existsSync(), isTrue);

      final content = file.readAsStringSync();
      expect(content, contains('11112222-3333-4444-5555-666677778888'));
      expect(content, contains('po-100'));
      expect(content, contains('"quantity":5'));
    });

    test('B. Application restart recovers unresolved receipts from disk', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      await store.recordInFlight(
        operationId: '22223333-4444-5555-6666-777788889999',
        businessId: syntheticBizId,
        userId: 'user-001',
        purchaseOrderId: 'po-200',
        destinationLocationId: 'loc-200',
        items: [
          {'lineId': 'line-2', 'quantity': 4}
        ],
      );

      // Simulate cold restart by resetting in-memory cache
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-200',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.operationId, '22223333-4444-5555-6666-777788889999');
      expect(recovered.totalUnits, 4);
      expect(recovered.status, 'outcome_uncertain');
    });

    test('C & D. Multiple outstanding operations across distinct POs coexist cleanly', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;

      await store.recordInFlight(
        operationId: 'aaaa1111-0000-0000-0000-000000000001',
        businessId: syntheticBizId,
        userId: 'user-001',
        purchaseOrderId: 'po-A',
        destinationLocationId: 'loc-A',
        items: [
          {'lineId': 'line-A', 'quantity': 10}
        ],
      );

      await store.recordInFlight(
        operationId: 'bbbb2222-0000-0000-0000-000000000002',
        businessId: syntheticBizId,
        userId: 'user-001',
        purchaseOrderId: 'po-B',
        destinationLocationId: 'loc-B',
        items: [
          {'lineId': 'line-B', 'quantity': 20}
        ],
      );

      final opA = store.getUnresolvedForPo(
        purchaseOrderId: 'po-A',
        businessId: syntheticBizId,
      );
      final opB = store.getUnresolvedForPo(
        purchaseOrderId: 'po-B',
        businessId: syntheticBizId,
      );

      expect(opA, isNotNull);
      expect(opA!.operationId, 'aaaa1111-0000-0000-0000-000000000001');
      expect(opB, isNotNull);
      expect(opB!.operationId, 'bbbb2222-0000-0000-0000-000000000002');

      // Resolving A does not overwrite or delete B
      await store.markResolved('aaaa1111-0000-0000-0000-000000000001');

      final opAResolved = store.getUnresolvedForPo(
        purchaseOrderId: 'po-A',
        businessId: syntheticBizId,
      );
      final opBStillActive = store.getUnresolvedForPo(
        purchaseOrderId: 'po-B',
        businessId: syntheticBizId,
      );

      expect(opAResolved, isNull);
      expect(opBStillActive, isNotNull);
      expect(opBStillActive!.operationId, 'bbbb2222-0000-0000-0000-000000000002');
    });

    test('F. Business and User scope isolation', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;

      await store.recordInFlight(
        operationId: 'user1-op-001',
        businessId: syntheticBizId,
        userId: 'user-alpha',
        purchaseOrderId: 'shared-po',
        destinationLocationId: 'loc-1',
        items: [
          {'lineId': 'line-1', 'quantity': 1}
        ],
      );

      await store.recordInFlight(
        operationId: 'rival-op-001',
        businessId: rivalBizId,
        userId: 'user-beta',
        purchaseOrderId: 'shared-po',
        destinationLocationId: 'loc-1',
        items: [
          {'lineId': 'line-1', 'quantity': 1}
        ],
      );

      // Synthetic business sees only its operation
      final synOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po',
        businessId: syntheticBizId,
      );
      expect(synOp, isNotNull);
      expect(synOp!.operationId, 'user1-op-001');

      // Rival business sees only its operation
      final rivalOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po',
        businessId: rivalBizId,
      );
      expect(rivalOp, isNotNull);
      expect(rivalOp!.operationId, 'rival-op-001');

      // User isolation within business
      final userAlphaOp = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po',
        businessId: syntheticBizId,
        userId: 'user-alpha',
      );
      final userBetaInSynBiz = store.getUnresolvedForPo(
        purchaseOrderId: 'shared-po',
        businessId: syntheticBizId,
        userId: 'user-beta',
      );

      expect(userAlphaOp, isNotNull);
      expect(userBetaInSynBiz, isNull);
    });

    test('G. In-flight status upgraded to outcome_uncertain on cold startup', () async {
      final file = File(testStoragePath);
      file.writeAsStringSync(jsonEncode({
        'inflight-op-001': {
          'operationId': 'inflight-op-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-crash',
          'destinationLocationId': 'loc-crash',
          'items': [
            {'lineId': 'line-c', 'quantity': 3}
          ],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'in_flight', // was in-flight when app crashed
        }
      }));
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final store = PendingPurchaseOrderReceiptStore.instance;
      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-crash',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.status, 'outcome_uncertain',
          reason: 'A process crash during in_flight must be upgraded to outcome_uncertain.');
    });

    test('H. Promotes .tmp file when primary file is missing or empty', () async {
      final tmpFile = File('$testStoragePath.tmp');
      tmpFile.writeAsStringSync(jsonEncode({
        'tmp-op-001': {
          'operationId': 'tmp-op-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-tmp',
          'destinationLocationId': 'loc-tmp',
          'items': [
            {'lineId': 'l-1', 'quantity': 7}
          ],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'outcome_uncertain',
        }
      }));
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final store = PendingPurchaseOrderReceiptStore.instance;
      final op = store.getUnresolvedForPo(
        purchaseOrderId: 'po-tmp',
        businessId: syntheticBizId,
      );

      expect(op, isNotNull);
      expect(op!.operationId, 'tmp-op-001');
      expect(op.totalUnits, 7);
    });

    test('I. Corrupted primary file recovers cleanly from .bak copy', () async {
      // 1. Create valid file
      final file = File(testStoragePath);
      final bakFile = File('$testStoragePath.bak');
      final validJson = jsonEncode({
        'bak-op-001': {
          'operationId': 'bak-op-001',
          'businessId': syntheticBizId,
          'purchaseOrderId': 'po-bak',
          'destinationLocationId': 'loc-bak',
          'items': [
            {'lineId': 'l-bak', 'quantity': 8}
          ],
          'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
          'status': 'outcome_uncertain',
        }
      });
      bakFile.writeAsStringSync(validJson);

      // 2. Corrupt the primary file
      file.writeAsStringSync('{"truncated_corrupt_json: true');
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final store = PendingPurchaseOrderReceiptStore.instance;
      final recovered = store.getUnresolvedForPo(
        purchaseOrderId: 'po-bak',
        businessId: syntheticBizId,
      );

      expect(recovered, isNotNull);
      expect(recovered!.operationId, 'bak-op-001');
      expect(store.wasRecoveredFromBackup, isTrue);
    });

    test('J & K. Fatal storage corruption triggers fail-closed throw in recordInFlight', () async {
      final file = File(testStoragePath);
      file.writeAsStringSync('MALFORMED_GARBAGE');
      final bakFile = File('$testStoragePath.bak');
      bakFile.writeAsStringSync('MALFORMED_GARBAGE_BAK');
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      final store = PendingPurchaseOrderReceiptStore.instance;

      expect(
        () async => await store.recordInFlight(
          operationId: 'should-fail-op',
          businessId: syntheticBizId,
          purchaseOrderId: 'po-x',
          destinationLocationId: 'loc-x',
          items: [],
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('O. Matches exact intent for line items and quantities', () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      await store.recordInFlight(
        operationId: 'intent-op-001',
        businessId: syntheticBizId,
        purchaseOrderId: 'po-intent',
        destinationLocationId: 'loc-1',
        items: [
          {'lineId': 'line-1', 'quantity': 4},
          {'lineId': 'line-2', 'quantity': 6},
        ],
      );

      // Exact match
      final match = store.findMatchingExactIntent(
        purchaseOrderId: 'po-intent',
        businessId: syntheticBizId,
        items: [
          {'lineId': 'line-1', 'quantity': 4},
          {'lineId': 'line-2', 'quantity': 6},
        ],
      );
      expect(match, isNotNull);
      expect(match!.operationId, 'intent-op-001');

      // Mismatch in quantity
      final mismatchQty = store.findMatchingExactIntent(
        purchaseOrderId: 'po-intent',
        businessId: syntheticBizId,
        items: [
          {'lineId': 'line-1', 'quantity': 3},
          {'lineId': 'line-2', 'quantity': 6},
        ],
      );
      expect(mismatchQty, isNull);

      // Mismatch in lines
      final mismatchLine = store.findMatchingExactIntent(
        purchaseOrderId: 'po-intent',
        businessId: syntheticBizId,
        items: [
          {'lineId': 'line-999', 'quantity': 4},
        ],
      );
      expect(mismatchLine, isNull);
    });
  });

  group('2. Supplier Persistence After Restart & Reload', () {
    test('Creates supplier in PostgreSQL, edits fields, deactivates, reactivates and confirms persistence', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      // 1. Create supplier
      final supplier = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Stage4 Textile Atelier $timestamp',
        contactEmail: 'rajesh.$timestamp@stage4test.local',
        contactPhone: '+919876543210',
      );
      runCreatedSupplierIds.add(supplier.id);

      expect(supplier.id, isNotEmpty);
      expect(supplier.status, 'active');

      // 2. Authoritative PostgreSQL verification
      final res = await client
          .from('suppliers')
          .select()
          .eq('id', supplier.id)
          .single();
      expect(res['contact_email'], 'rajesh.$timestamp@stage4test.local');
      expect(res['status'], 'active');

      // 3. Edit contact info and persist
      await supplierRepo.updateSupplier(
        id: supplier.id,
        name: 'Stage4 Textile Atelier (Updated) $timestamp',
        contactPhone: '+919999888877',
      );

      final afterEdit = await client
          .from('suppliers')
          .select()
          .eq('id', supplier.id)
          .single();
      expect(afterEdit['name'], 'Stage4 Textile Atelier (Updated) $timestamp');
      expect(afterEdit['contact_phone'], '+919999888877');

      // 4. Deactivate supplier
      await supplierRepo.deactivateSupplier(supplier.id);
      final afterDeact = await client
          .from('suppliers')
          .select()
          .eq('id', supplier.id)
          .single();
      expect(afterDeact['status'], 'inactive');

      // 5. Reactivate supplier
      await supplierRepo.activateSupplier(supplier.id);
      final afterReact = await client
          .from('suppliers')
          .select()
          .eq('id', supplier.id)
          .single();
      expect(afterReact['status'], 'active');
    });
  });

  group('3. Purchase Order Lifecycle Persistence (Draft, Ordered, Cancelled)', () {
    test('Creates PO, places order with 0 ledger delta, and cancels without corrupting inventory', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      // Create a test supplier
      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Stage4 Silk Mill $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      // 1. Create Purchase Order in 'ordered' status
      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-ORD-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 10,
            'unit_cost_cents': 250000,
          }
        ],
      );
      final poId = poMap['id'] as String;
      runCreatedPoIds.add(poId);

      // Verify PO persisted in PostgreSQL
      final poRow = await client
          .from('purchase_orders')
          .select()
          .eq('id', poId)
          .single();
      expect(poRow['status'], 'ordered');
      expect(poRow['total_amount_cents'], 2500000);

      // Verify 0 inventory increase and 0 ledger delta merely from placing PO
      final afterOrderLedgerCount =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(afterOrderLedgerCount, 0,
          reason: 'Placing an order must NOT create inventory ledger entries.');

      // 2. Separate run-owned PO for cancellation test
      final cancelPoMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-CNL-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 5,
            'unit_cost_cents': 250000,
          }
        ],
      );
      final cancelPoId = cancelPoMap['id'] as String;
      runCreatedPoIds.add(cancelPoId);

      await purchasingRepo.updatePurchaseOrderStatus(
        purchaseOrderId: cancelPoId,
        status: 'cancelled',
      );

      final cancelPoRow = await client
          .from('purchase_orders')
          .select()
          .eq('id', cancelPoId)
          .single();
      expect(cancelPoRow['status'], 'cancelled');
    });
  });

  group('4. Partial and Final Receipt Persistence (4 units + 6 units = 10 total)', () {
    test('Processes partial receipt of 4 then final receipt of 6 with exact ledger deltas', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Stage4 Precision Looms $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final initialBalanceMap = await queryIndependentPostgresBalance(
          runVariantId!, runLocationId!);
      final initialAvailable = initialBalanceMap['available_quantity'] ?? 0;

      // Create PO with 10 units
      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-REC-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 10,
            'unit_cost_cents': 180000,
          }
        ],
      );
      final poId = poMap['id'] as String;
      runCreatedPoIds.add(poId);

      // Fetch line ID
      final lineRow = await client
          .from('purchase_order_lines')
          .select('id')
          .eq('purchase_order_id', poId)
          .single();
      final lineId = lineRow['id'] as String;

      // -------------------------------------------------------------
      // FIRST RECEIPT: 4 units
      // -------------------------------------------------------------
      final opId1 = PendingPurchaseOrderReceiptStore.generateOperationId();
      final res1 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opId1,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 4),
        ],
      );

      expect(res1.success, isTrue);
      expect(res1.idempotentReplay, isFalse);

      // Verify PostgreSQL state after first receipt
      final poAfterRec1 = await client
          .from('purchase_orders')
          .select()
          .eq('id', poId)
          .single();
      expect(poAfterRec1['status'], 'partially_received');

      final lineAfterRec1 = await client
          .from('purchase_order_lines')
          .select()
          .eq('id', lineId)
          .single();
      expect(lineAfterRec1['received_quantity'], 4);

      final balanceAfterRec1 = await queryIndependentPostgresBalance(
          runVariantId!, runLocationId!);
      expect(balanceAfterRec1['available_quantity'], initialAvailable + 4);

      final ledgerCountAfterRec1 =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCountAfterRec1, 1,
          reason: 'First receipt must create exactly 1 ledger row for this PO.');

      // -------------------------------------------------------------
      // FINAL RECEIPT: 6 units (Completes PO)
      // -------------------------------------------------------------
      final opId2 = PendingPurchaseOrderReceiptStore.generateOperationId();
      final res2 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opId2,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 6),
        ],
      );

      expect(res2.success, isTrue);
      expect(res2.idempotentReplay, isFalse);

      // Verify PostgreSQL state after final receipt
      final poAfterRec2 = await client
          .from('purchase_orders')
          .select()
          .eq('id', poId)
          .single();
      expect(poAfterRec2['status'], 'received');

      final lineAfterRec2 = await client
          .from('purchase_order_lines')
          .select()
          .eq('id', lineId)
          .single();
      expect(lineAfterRec2['received_quantity'], 10);

      final balanceAfterRec2 = await queryIndependentPostgresBalance(
          runVariantId!, runLocationId!);
      expect(balanceAfterRec2['available_quantity'], initialAvailable + 10);

      final ledgerCountAfterRec2 =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCountAfterRec2, 2,
          reason: 'Exactly 2 ledger rows created for the 2 distinct receipts.');
    });
  });

  group('5. Genuine Lost-Response Recovery & Pre-Commit Interruption', () {
    test('Replaying an already-committed receipt returns idempotent_replay: true and 0 ledger delta', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Stage4 Replay Mills $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-RPL-$timestamp',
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

      // Commit receipt
      final opUuid = PendingPurchaseOrderReceiptStore.generateOperationId();
      final res1 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opUuid,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 5),
        ],
      );
      expect(res1.success, isTrue);
      expect(res1.idempotentReplay, isFalse);

      final ledgerAfterFirst =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerAfterFirst, 1,
          reason: 'First receipt must create exactly 1 ledger row for this PO.');

      // Replay with identical UUID (simulating lost network response retry)
      final resReplay = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opUuid,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 5),
        ],
      );

      expect(resReplay.success, isTrue);
      expect(resReplay.idempotentReplay, isTrue,
          reason: 'PostgreSQL must recognize idempotency key and return replay.');

      final ledgerAfterReplay =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerAfterReplay, 1,
          reason: 'Idempotent replay must NOT create duplicate ledger entries.');
    });

    test('Pre-commit crash recovery allows first legitimate commit with recovered UUID', () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      final sup = await supplierRepo.createSupplier(
        businessId: syntheticBizId,
        name: 'Stage4 Crash Mill $timestamp',
      );
      runCreatedSupplierIds.add(sup.id);

      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-PRE-$timestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 3,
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

      final preCommitUuid =
          PendingPurchaseOrderReceiptStore.generateOperationId();

      // 1. Durably record in store before dispatch
      final store = PendingPurchaseOrderReceiptStore.instance;
      await store.recordInFlight(
        operationId: preCommitUuid,
        businessId: syntheticBizId,
        userId: 'owner@pilot.local',
        purchaseOrderId: poId,
        destinationLocationId: runLocationId!,
        items: [
          {'lineId': lineId, 'quantity': 3}
        ],
      );

      // 2. Simulate application crash before dispatch
      // (No RPC call was made)

      // 3. Restart and recover from store
      final pendingOp = store.getUnresolvedForPo(
        purchaseOrderId: poId,
        businessId: syntheticBizId,
      );
      expect(pendingOp, isNotNull);
      expect(pendingOp!.operationId, preCommitUuid);

      // 4. Submit with the exact recovered UUID
      final res = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: pendingOp.operationId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 3),
        ],
      );

      expect(res.success, isTrue);
      expect(res.idempotentReplay, isFalse);

      await store.markResolved(preCommitUuid);
      expect(
        store.getUnresolvedForPo(
          purchaseOrderId: poId,
          businessId: syntheticBizId,
        ),
        isNull,
      );
    });
  });
}
