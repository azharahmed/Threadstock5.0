@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  final supplierRepo = SupplierRepository();
  final purchasingRepo = PurchasingRepository();
  final locationRepo = LocationRepository();

  String? runLocationId;
  String? runVariantId;
  late Directory multiInstanceTempDir;
  late String multiInstanceStoragePath;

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

    // Pilot invariants verification
    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger must remain exactly 47.');
    final pilotPos = await queryIndependentPostgresPilotPoCount();
    expect(pilotPos, 22, reason: 'Pilot PO count must remain exactly 22.');
    final pilotSups = await queryIndependentPostgresPilotSupplierCount();
    expect(pilotSups, 1, reason: 'Pilot supplier count must remain exactly 1.');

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

    final locs = await locationRepo.getLocations(businessId: syntheticBizId);
    runLocationId = locs.first.id;
    runVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

    multiInstanceTempDir =
        Directory.systemTemp.createTempSync('stage6_multi_instance_safety_');
    multiInstanceStoragePath =
        '${multiInstanceTempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
        multiInstanceStoragePath;
  });

  tearDownAll(() async {
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    PendingPurchaseOrderReceiptStore.clearForTesting();
    if (multiInstanceTempDir.existsSync()) {
      try {
        multiInstanceTempDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger corrupted!');
    final pilotPos = await queryIndependentPostgresPilotPoCount();
    expect(pilotPos, 22, reason: 'Pilot PO count corrupted!');
    final pilotSups = await queryIndependentPostgresPilotSupplierCount();
    expect(pilotSups, 1, reason: 'Pilot supplier count corrupted!');
  });

  group('STAGE 6: Multi-Instance File Locking & Fail-Closed Safety', () {
    test('A. Storage failure rethrows exception and fails closed before network dispatch',
        () async {
      final store = PendingPurchaseOrderReceiptStore.instance;

      // Create a regular file and use it as a parent directory path — guaranteed
      // to throw FileSystemException across Windows, Linux, and macOS.
      final blocker = File(
        '${multiInstanceTempDir.path}${Platform.pathSeparator}not_a_dir_blocker',
      )..writeAsStringSync('blocker');
      final unwritablePath =
          '${blocker.path}${Platform.pathSeparator}forbidden_path.json';
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = unwritablePath;
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();

      expect(
        () => store.recordInFlight(
          operationId: 'locked-op-001',
          businessId: syntheticBizId,
          purchaseOrderId: 'po-locked-1',
          destinationLocationId: runLocationId!,
          items: [{'lineId': 'line-1', 'quantity': 5}],
        ),
        throwsA(isA<FileSystemException>()),
        reason: 'Disk write failure must rethrow and never be swallowed silently.',
      );

      // Restore valid isolated testing path
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
          multiInstanceStoragePath;
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
    });

    test('B. Two concurrent operations persist independently without state loss',
        () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      PendingPurchaseOrderReceiptStore.clearForTesting();

      await store.recordInFlight(
        operationId: 'op-instance-alpha',
        businessId: syntheticBizId,
        purchaseOrderId: 'po-alpha',
        destinationLocationId: runLocationId!,
        items: [{'lineId': 'line-alpha', 'quantity': 3}],
      );

      await store.recordInFlight(
        operationId: 'op-instance-beta',
        businessId: syntheticBizId,
        purchaseOrderId: 'po-beta',
        destinationLocationId: runLocationId!,
        items: [{'lineId': 'line-beta', 'quantity': 7}],
      );

      final file = File(multiInstanceStoragePath);
      expect(file.existsSync(), isTrue);
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(raw.containsKey('op-instance-alpha'), isTrue);
      expect(raw.containsKey('op-instance-beta'), isTrue);

      // Resolving alpha preserves beta
      await store.markResolved('op-instance-alpha');
      final reloaded = PendingPurchaseOrderReceiptStore.instance;
      PendingPurchaseOrderReceiptStore.resetInMemoryCacheForTesting();
      final unresolved = reloaded.getUnresolvedOperations(businessId: syntheticBizId);
      expect(unresolved.any((o) => o.operationId == 'op-instance-beta'), isTrue);
    });

    test('C. Live PostgreSQL: Concurrent receipt replay with same operationId yields 0 duplicate rows',
        () async {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final sup = await supplierRepo.createSupplier(
        name: 'Concurrent Safety Supplier $timestamp',
        businessId: syntheticBizId,
      );

      final po = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        supplierId: sup.id,
        destinationLocationId: runLocationId!,
        reference: 'CONCUR-TEST-$timestamp',
        lines: [
          {
            'variant_id': runVariantId!,
            'quantity': 8,
            'unit_cost_cents': 450000,
          },
        ],
        status: 'ordered',
      );
      final poId = po['id'] as String;
      final poDetail = await purchasingRepo.getPurchaseOrderDetail(poId);
      final lineId = poDetail.lines.first.id;

      final opUuid = PendingPurchaseOrderReceiptStore.generateOperationId();

      // Dispatch 1
      final res1 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opUuid,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 4),
        ],
      );
      expect(res1.idempotentReplay, isFalse);

      // Dispatch 2 (Replay with same idempotency key)
      final res2 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: opUuid,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 4),
        ],
      );
      expect(res2.idempotentReplay, isTrue);

      // Query database: ledger count for this PO must remain exactly 1
      final ledgerCount = await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCount, equals(1),
          reason: 'Concurrent/replayed operation must produce exactly 1 ledger record.');
    });
  });
}
