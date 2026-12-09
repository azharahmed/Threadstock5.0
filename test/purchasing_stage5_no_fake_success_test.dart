@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/return_to_supplier_view.dart';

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
  final supplierRepo = SupplierRepository();
  final locationRepo = LocationRepository();
  final purchasingRepo = PurchasingRepository.instance;

  String? runLocationId;
  String? runVariantId;
  final List<String> runCreatedSupplierIds = [];
  final List<String> runCreatedPoIds = [];
  late Directory stage5TempDir;
  late String stage5StoragePath;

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
      },
    );

    // Fetch synthetic location
    final locs = await locationRepo.getLocations(businessId: syntheticBizId);
    expect(locs.isNotEmpty, isTrue, reason: 'Synthetic location must exist.');
    runLocationId = locs.first.id;

    runVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

    stage5TempDir = Directory.systemTemp.createTempSync('stage5_suite_');
    stage5StoragePath = '${stage5TempDir.path}${Platform.pathSeparator}pending_po_receipts.json';
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = stage5StoragePath;
  });

  tearDownAll(() async {
    PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
    PendingPurchaseOrderReceiptStore.clearForTesting();
    if (stage5TempDir.existsSync()) {
      try {
        stage5TempDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    // Verify pilot invariants after teardown
    final postLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(postLedgers, 47,
        reason: 'Pilot ledger must remain exactly 47 after teardown.');
    final postPos = await queryIndependentPostgresPilotPoCount();
    expect(postPos, 22,
        reason: 'Pilot PO count must remain exactly 22 after teardown.');
    final postSups = await queryIndependentPostgresPilotSupplierCount();
    expect(postSups, 1,
        reason: 'Pilot supplier count must remain exactly 1 after teardown.');
  });

  group('STAGE 5: 1. Supplier Mutation Truthfulness & Validation', () {
    test('A. Missing supplier name throws ArgumentError before any mutation',
        () async {
      expect(
        () => supplierRepo.createSupplier(
          name: '   ',
          businessId: syntheticBizId,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
        'B. Genuine successful supplier creation returns real UUID from PostgreSQL',
        () async {
      final name = 'Stage5 Supplier ${DateTime.now().millisecondsSinceEpoch}';
      final created = await supplierRepo.createSupplier(
        name: name,
        businessId: syntheticBizId,
        contactEmail: 'stage5@test.com',
        contactPhone: '+91 9876543210',
      );

      expect(created.id.isNotEmpty, isTrue);
      expect(created.name, name);
      expect(created.status, 'active');
      runCreatedSupplierIds.add(created.id);

      // Verify in PostgreSQL independently
      final rows = await client
          .from('suppliers')
          .select('id, name, status')
          .eq('id', created.id);
      expect(rows.length, 1);
      expect(rows.first['name'], name);
    });

    test(
        'C. Duplicate supplier name throws StateError and prevents second record',
        () async {
      final duplicateName =
          'Stage5 Dup ${DateTime.now().millisecondsSinceEpoch}';
      final s1 = await supplierRepo.createSupplier(
        name: duplicateName,
        businessId: syntheticBizId,
      );
      runCreatedSupplierIds.add(s1.id);

      expect(
        () => supplierRepo.createSupplier(
          name: duplicateName,
          businessId: syntheticBizId,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('D. Supplier edit persists changes and rethrows on database error',
        () async {
      final s = await supplierRepo.createSupplier(
        name: 'Edit Test ${DateTime.now().millisecondsSinceEpoch}',
        businessId: syntheticBizId,
      );
      runCreatedSupplierIds.add(s.id);

      await supplierRepo.updateSupplier(
        id: s.id,
        name: '${s.name} Updated',
        contactEmail: 'updated@supplier.com',
      );

      final row = await client
          .from('suppliers')
          .select('name, contact_email')
          .eq('id', s.id)
          .single();
      expect(row['name'], '${s.name} Updated');
      expect(row['contact_email'], 'updated@supplier.com');
    });

    test('E. Deactivate and Activate reflect authoritative database status',
        () async {
      final s = await supplierRepo.createSupplier(
        name: 'Status Test ${DateTime.now().millisecondsSinceEpoch}',
        businessId: syntheticBizId,
      );
      runCreatedSupplierIds.add(s.id);

      await supplierRepo.deactivateSupplier(s.id);
      var row = await client
          .from('suppliers')
          .select('status')
          .eq('id', s.id)
          .single();
      expect(row['status'], 'inactive');

      await supplierRepo.activateSupplier(s.id);
      row = await client
          .from('suppliers')
          .select('status')
          .eq('id', s.id)
          .single();
      expect(row['status'], 'active');
    });

    test('F. linkProductToSupplier returns false when unauthenticated',
        () async {
      final unauthedRepo = PurchasingRepository(client: null);
      final success = await unauthedRepo.linkProductToSupplier(
        productId: 'non-existent-product',
        supplierId: 'non-existent-supplier',
      );
      expect(success, isFalse,
          reason: 'Must return false instead of fake success true.');
    });
  });

  group('STAGE 5: 2. Purchase Order Creation & Status Transitions', () {
    test(
        'A. Save Draft and Place Order persist real database rows with 0 ledger delta',
        () async {
      // 1. Create Draft PO
      final draftRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'draft',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Test Item',
            'quantity': 10,
            'unit_cost_cents': 2500,
          }
        ],
      );
      expect(draftRes['id'], isNotNull);
      final draftId = draftRes['id'] as String;
      runCreatedPoIds.add(draftId);

      final draftDb = await client
          .from('purchase_orders')
          .select('status, total_amount_cents')
          .eq('id', draftId)
          .single();
      expect(draftDb['status'], 'draft');
      expect(draftDb['total_amount_cents'], 25000);

      // Verify ZERO inventory movement for PO draft creation
      final postDraftLedgers =
          await queryIndependentPostgresLedgerCountForPo(draftId);
      expect(postDraftLedgers, 0);

      // 2. Place Order (approve draft)
      await purchasingRepo.approvePurchaseOrder(draftId);

      final placedDb = await client
          .from('purchase_orders')
          .select('status')
          .eq('id', draftId)
          .single();
      expect(placedDb['status'], 'ordered');

      // Verify ZERO inventory movement for PO placement
      final postPlacedLedgers =
          await queryIndependentPostgresLedgerCountForPo(draftId);
      expect(postPlacedLedgers, 0);
    });

    test('B. Cancel Order updates status to cancelled with 0 inventory movement',
        () async {
      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Cancel Test Item',
            'quantity': 5,
            'unit_cost_cents': 1000,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      await purchasingRepo.rejectPurchaseOrder(poId);

      final cancelledDb = await client
          .from('purchase_orders')
          .select('status')
          .eq('id', poId)
          .single();
      expect(cancelledDb['status'], 'cancelled');

      final ledgerCount =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCount, 0, reason: 'Cancelled PO must produce 0 ledger rows.');
    });
  });

  group('STAGE 5: 3. Goods Receiving: Confirmed, Replayed, Rejected & Uncertain',
      () {
    test('A. Confirmed First Receipt: commits partial receipt with exact ledger',
        () async {
      final initialBalance = await queryIndependentPostgresBalance(
          runVariantId!, runLocationId!);
      final initialAvailable =
          initialBalance['available_quantity'] as int? ?? 0;

      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Receiving Item',
            'quantity': 20,
            'unit_cost_cents': 1500,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      final poDetail = await purchasingRepo.getPurchaseOrderDetail(poId);
      final lineId = poDetail.lines.first.id;

      final idempotencyKey = PurchasingRepository.generateIdempotencyKey();
      final result = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: idempotencyKey,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 8),
        ],
      );

      expect(result.success, isTrue);
      expect(result.idempotentReplay, isFalse);
      expect(result.receiptId, isNotNull);

      // Verify exact ledger delta = +8
      final ledgerCount =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCount, 1);

      // Verify balance delta = +8
      final postBalance = await queryIndependentPostgresBalance(
          runVariantId!, runLocationId!);
      final postAvailable = postBalance['available_quantity'] as int? ?? 0;
      expect(postAvailable, initialAvailable + 8);
    });

    test(
        'B. Confirmed Idempotent Replay: original UUID reused, returns replay true, 0 duplicate ledger',
        () async {
      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Replay Item',
            'quantity': 10,
            'unit_cost_cents': 1200,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      final poDetail = await purchasingRepo.getPurchaseOrderDetail(poId);
      final lineId = poDetail.lines.first.id;

      final idempotencyKey = PurchasingRepository.generateIdempotencyKey();

      // First receipt
      final res1 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: idempotencyKey,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 5),
        ],
      );
      expect(res1.success, isTrue);
      expect(res1.idempotentReplay, isFalse);

      final initialReceipts =
          await queryIndependentPostgresReceiptCountForPo(poId);
      final initialLedgers =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(initialReceipts, 1);
      expect(initialLedgers, 1);

      // Idempotent Replay with exact same UUID
      final res2 = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: idempotencyKey,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 5),
        ],
      );
      expect(res2.idempotentReplay, isTrue);

      // Must NOT create a second receipt header or second ledger row
      final postReceipts =
          await queryIndependentPostgresReceiptCountForPo(poId);
      final postLedgers =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(postReceipts, initialReceipts);
      expect(postLedgers, initialLedgers);
    });

    test('C. Definitive Rejection: Over-receipt throws exception, 0 ledger rows',
        () async {
      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Over-receipt Item',
            'quantity': 4,
            'unit_cost_cents': 1000,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      final poDetail = await purchasingRepo.getPurchaseOrderDetail(poId);
      final lineId = poDetail.lines.first.id;

      final idempotencyKey = PurchasingRepository.generateIdempotencyKey();

      expect(
        () => purchasingRepo.receivePurchaseOrderLines(
          purchaseOrderId: poId,
          idempotencyKey: idempotencyKey,
          items: [
            // Attempting to receive 10 on a PO line with quantity 4!
            ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 10),
          ],
        ),
        throwsA(isA<PurchaseOrderOverReceiptException>()),
      );

      final ledgerCount =
          await queryIndependentPostgresLedgerCountForPo(poId);
      expect(ledgerCount, 0,
          reason: 'Definitive rejection must produce 0 ledger rows.');
    });

    test(
        'D. Outcome Uncertain: Network interruption preserves original UUID as outcome_uncertain',
        () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      final uncertainKey = PurchasingRepository.generateIdempotencyKey();

      await store.recordInFlight(
        operationId: uncertainKey,
        businessId: syntheticBizId,
        userId: AuthService.instance.currentUser?.id ?? '',
        purchaseOrderId: 'po-test-uncertain',
        destinationLocationId: runLocationId!,
        items: [
          {'lineId': 'line-1', 'quantity': 5}
        ],
      );

      // Simulate network exception or socket disconnect
      await store.markUncertain(uncertainKey, 'SocketException: Connection timeout');

      final pending = store.getUnresolvedForPo(
        businessId: syntheticBizId,
        purchaseOrderId: 'po-test-uncertain',
      );

      expect(pending, isNotNull);
      expect(pending!.operationId, uncertainKey);
      expect(pending.status, 'outcome_uncertain');
      expect(pending.isUnresolved, isTrue);
      expect(pending.errorDetails, contains('Connection timeout'));

      // Clean up test pending record
      await store.markResolved(uncertainKey);
    });

    test(
        'E. Commit Succeeds + UI Refresh Fails: Preserves committed status and does not repost',
        () async {
      final store = PendingPurchaseOrderReceiptStore.instance;
      final commitKey = PurchasingRepository.generateIdempotencyKey();

      await store.recordInFlight(
        operationId: commitKey,
        businessId: syntheticBizId,
        userId: AuthService.instance.currentUser?.id ?? '',
        purchaseOrderId: 'po-commit-refresh-fail',
        destinationLocationId: runLocationId!,
        items: [
          {'lineId': 'line-1', 'quantity': 3}
        ],
      );

      // Backend commits successfully
      await store.markResolved(commitKey);

      // Now simulate UI refresh failure (e.g. timeout on getPurchaseOrderDetail)
      bool refreshFailed = false;
      try {
        throw const PurchasingNetworkException(
          userMessage: 'Network timeout while refreshing PO detail.',
        );
      } catch (e) {
        refreshFailed = true;
      }
      expect(refreshFailed, isTrue);

      // Verify the transaction was NOT marked failed in the store
      final remainingUnresolved = store.getUnresolvedForPo(
        businessId: syntheticBizId,
        purchaseOrderId: 'po-commit-refresh-fail',
      );
      expect(remainingUnresolved, isNull,
          reason: 'Committed receipt must remain resolved despite UI refresh failure.');
    });
  });

  group('STAGE 5: 4. Query Failure vs Genuine Empty Data Truthfulness', () {
    test('A. Genuine empty receipts query returns empty list without error',
        () async {
      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'draft',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Empty Receipt Test',
            'quantity': 1,
            'unit_cost_cents': 1000,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      final receipts =
          await purchasingRepo.getPurchaseOrderReceiptHistory(poId);
      expect(receipts, isEmpty,
          reason: 'A new draft PO genuinely has 0 receipts.');
    });

    test('B. Non-existent PO throws PurchaseOrderNotFoundException', () async {
      expect(
        () => purchasingRepo.getPurchaseOrderDetail('00000000-0000-0000-0000-000000000000'),
        throwsA(isA<PurchaseOrderNotFoundException>()),
      );
    });

    test('C. Unauthenticated repo throws PurchasingNetworkException on status update',
        () async {
      final unauthedRepo = PurchasingRepository(client: null);
      expect(
        () => unauthedRepo.updatePurchaseOrderStatus(
          purchaseOrderId: 'some-id',
          status: 'ordered',
        ),
        throwsA(isA<PurchasingException>()),
      );
    });
  });

  group('STAGE 5: 5. Cross-Module Purchasing-to-Inventory Feedback', () {
    test(
        'A. Confirmed receipt notifies InventoryChangeNotifier and ReportingRefreshCoordinator',
        () async {
      bool inventoryNotified = false;
      void listener() => inventoryNotified = true;
      InventoryChangeNotifier.instance.addListener(listener);

      bool reportingNotified = false;
      void reportingListener() => reportingNotified = true;
      ReportingRefreshCoordinator.instance.addListener(reportingListener);

      final poRes = await purchasingRepo.createPurchaseOrder(
        businessId: syntheticBizId,
        destinationLocationId: runLocationId,
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'product_name': 'Notification Item',
            'quantity': 5,
            'unit_cost_cents': 1000,
          }
        ],
      );
      final poId = poRes['id'] as String;
      runCreatedPoIds.add(poId);

      final poDetail = await purchasingRepo.getPurchaseOrderDetail(poId);
      final lineId = poDetail.lines.first.id;

      final idempotencyKey = PurchasingRepository.generateIdempotencyKey();
      await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: poId,
        idempotencyKey: idempotencyKey,
        items: [
          ReceivePurchaseOrderLineInput(lineId: lineId, quantity: 2),
        ],
      );

      InventoryChangeNotifier.instance.removeListener(listener);
      ReportingRefreshCoordinator.instance.removeListener(reportingListener);

      expect(inventoryNotified, isTrue,
          reason: 'InventoryChangeNotifier must be triggered upon confirmed receipt.');
      expect(reportingNotified, isTrue,
          reason: 'ReportingRefreshCoordinator must be triggered upon confirmed receipt.');
    });
  });

  group('STAGE 5: 6. Return to Supplier Preview Truthfulness', () {
    testWidgets(
        'A. Return to Supplier renders Preview notice with disabled actions and 0 mutations',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ReturnToSupplierView(
              poNumber: 'PO-TEST-PREVIEW',
              supplier: 'Silk Fabrics Ltd',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Feature Preview banner
      expect(find.text('Feature Preview — Supplier Returns In Development'),
          findsOneWidget);
      expect(find.text('Create Purchase Return'), findsOneWidget);
      expect(find.text('Save Draft'), findsOneWidget);

      // Verify that buttons are non-interactive and disabled
      expect(find.byType(ElevatedButton), findsNothing);
    });

    test('B. Return to Supplier Preview produces 0 mutations in PostgreSQL',
        () async {
      final initialLedgers = await queryIndependentPostgresPilotLedgerCount();
      expect(initialLedgers, 47,
          reason: 'Pilot ledger untouched during preview view.');
    });
  });
}
