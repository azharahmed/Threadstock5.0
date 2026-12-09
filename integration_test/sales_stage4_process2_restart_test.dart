import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';
  const rivalBizId = '99999999-9999-9999-9999-999999999999';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/sales_stage4_real_persistence/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/8344adcc-7e0d-4e19-96e9-619ab8a88071');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 600));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final bytes = byteData.buffer.asUint8List();
        final localFile = File('${screenshotDir.path}/$filename');
        localFile.writeAsBytesSync(bytes);

        if (artifactDir.existsSync()) {
          final artFile = File('${artifactDir.path}/$filename');
          artFile.writeAsBytesSync(bytes);
        }

        debugPrint(
          '📸 [PROCESS #2 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [PROCESS #2 SCREENSHOT] Boundary not found for $filename');
    }
  }

  Future<int> queryPilotLedgerCount() async {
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
      '-c',
      "SELECT count(*) FROM inventory_ledger WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryPilotPoCount() async {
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
      '-c',
      "SELECT count(*) FROM purchase_orders WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryPilotSalesCount() async {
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
      '-c',
      "SELECT count(*) FROM sales WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<Map<String, dynamic>> queryPostgresBalance(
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
      'available_qty': int.tryParse(parts[0]) ?? 0,
      'committed_qty': int.tryParse(parts[1]) ?? 0,
      'damaged_qty': int.tryParse(parts[2]) ?? 0,
      'on_hand_qty': int.tryParse(parts[3]) ?? 0,
    };
  }

  Future<int> queryPostgresLedgerCountForVariant(String variantId) async {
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
      '-c',
      "SELECT count(*) FROM inventory_ledger WHERE variant_id = '$variantId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  testWidgets(
    'STAGE 4 WINDOWS COLD RESTART — PROCESS #2 (COLD RELAUNCH, PERSISTENCE RECOVERY & IDEMPOTENT REPLAY)',
    (tester) async {
      final osPid2 = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('STAGE 4 SALES WINDOWS PROCESS #2 STARTING (NEW OS PROCESS)');
      debugPrint('OS PID: $osPid2');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Process Boundary Verification
      final manifestFile = File(
          'test_reports/sales_stage4_real_persistence/cold_restart_manifest.json');
      expect(manifestFile.existsSync(), isTrue,
          reason: 'Cold restart manifest must exist from Process 1');
      final manifest =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;

      final osPid1 = manifest['process1_pid'] as int;
      debugPrint('[Process Boundary Measurement]');
      debugPrint('  Process 1 OS PID: $osPid1');
      debugPrint('  Process 2 OS PID: $osPid2');
      expect(osPid2, isNot(equals(osPid1)),
          reason:
              'Process 2 must execute in a distinct Windows OS process boundary with a different PID');

      manifest['process2_pid'] = osPid2;
      manifest['process2_timestamp'] = startTime;
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Pre-flight check: pilot invariants must remain strictly preserved
      final pilotLedgerBefore = await queryPilotLedgerCount();
      expect(pilotLedgerBefore, equals(47),
          reason: 'Pilot ledger must be 47 rows');
      final pilotPoBefore = await queryPilotPoCount();
      expect(pilotPoBefore, equals(22), reason: 'Pilot POs must be 22 rows');
      final pilotSalesBefore = await queryPilotSalesCount();
      expect(pilotSalesBefore, equals(1), reason: 'Pilot sales must be 1 row');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Authenticate as Owner
      debugPrint('[Process #2] Authenticating as Owner...');
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      final targetBizId = manifest['business_id'] as String;
      final runLocationId = manifest['location_id'] as String;
      final runCustomerId = manifest['customer_id'] as String;
      final runCustomerName = manifest['customer_name'] as String;
      final runVariantId = manifest['variant_id'] as String;
      final runSaleId = manifest['sale_id'] as String;
      final runSaleNumber = manifest['sale_number'] as String;
      final saleOpId = manifest['sale_op_id'] as String;
      final saleTotalMinor = manifest['sale_total_minor'] as int;

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'sales.view',
          'sales.create',
          'sales.returns',
          'customers.view',
          'customers.manage',
          'inventory.view',
          'inventory.manage',
          'locations.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
      CurrentBusinessService.instance.setSelectedLocation(runLocationId);

      final salesRepo = SalesRepository.instance;

      // 2. Cold Recovery of Unresolved Sale Operation
      debugPrint('[Process #2] Recovering unresolved sale operation from disk...');
      final unresolvedOp = PendingSaleOperationStore.instance.getUnresolvedSale(
        businessId: targetBizId,
        locationId: runLocationId,
      );
      expect(unresolvedOp, isNotNull,
          reason: 'Unresolved sale operation must be recovered from disk on cold restart');
      expect(unresolvedOp!.operationId, equals(saleOpId));
      expect(unresolvedOp.totalMinor, equals(saleTotalMinor));
      expect(unresolvedOp.status, equals('outcome_uncertain'));

      // 3. Mount UI and capture recovery view
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: SalesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(
        tester,
        '03_sales_stage4_process2_recovered_uncertain_sale.png',
      );

      // 4. Idempotent Replay & Reconciliation via completeSale
      debugPrint('[Process #2] Reconciling sale via completeSale with identical key...');
      final balBeforeReplay =
          await queryPostgresBalance(runVariantId, runLocationId);
      final ledgerBeforeReplay =
          await queryPostgresLedgerCountForVariant(runVariantId);

      final replayResult = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: runLocationId,
        customerId: runCustomerId,
        customerName: runCustomerName,
        subtotal: 5400.0,
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 5400.0,
        currencyCode: 'INR',
        note: 'Stage 4 Native Windows Cold Restart Lost Response Sale',
        idempotencyKey: saleOpId,
        items: unresolvedOp.items,
        payments: unresolvedOp.payments,
      );

      expect(replayResult.success, isTrue);
      expect(replayResult.sale!.id, equals(runSaleId));
      expect(replayResult.sale!.saleNumber, equals(runSaleNumber));

      // Invariant: Balance and ledger count must NOT change upon idempotent replay
      final balAfterReplay =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balAfterReplay['available_qty'],
          equals(balBeforeReplay['available_qty']));
      final ledgerAfterReplay =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(ledgerAfterReplay, equals(ledgerBeforeReplay));

      // Mark operation confirmed in store
      await PendingSaleOperationStore.instance.markSaleResolved(
        saleOpId,
        serverSaleId: runSaleId,
        serverSaleNumber: runSaleNumber,
      );
      expect(
        PendingSaleOperationStore.instance.getSaleOperation(saleOpId)!.isConfirmed,
        isTrue,
      );

      // 5. Customer Persistence Verification across cold restart
      debugPrint('[Process #2] Verifying customer persistence across cold restart...');
      final customers = await salesRepo.getCustomers(businessId: targetBizId);
      final foundCust = customers.where((c) => c.id == runCustomerId);
      expect(foundCust, isNotEmpty,
          reason: 'Customer created in Process #1 must persist and reload in Process #2');
      expect(foundCust.first.name, equals(runCustomerName));
      expect(foundCust.first.phone, equals(manifest['customer_phone']));

      final rivalCusts = await salesRepo.getCustomers(businessId: rivalBizId);
      expect(rivalCusts.where((c) => c.id == runCustomerId), isEmpty,
          reason: 'Customer must not be visible to rival business across cold restart');

      // 6. Native Return Lost-Response Recovery (Staged in Process #1)
      debugPrint('[Process #2] Recovering unresolved customer return staged in Process #1...');
      final returnOpId = manifest['return_op_id'] as String;
      final expectedReturnId = manifest['return_id'] as String;
      final returnSaleId = manifest['return_sale_id'] as String;
      final returnSaleLineId = manifest['return_sale_line_id'] as String;

      final unresolvedReturn =
          PendingSaleOperationStore.instance.getReturnOperation(returnOpId);
      expect(unresolvedReturn, isNotNull,
          reason: 'Unresolved return operation must be recovered from disk on cold restart');
      expect(unresolvedReturn!.operationId, equals(returnOpId));
      expect(unresolvedReturn.status, equals('outcome_uncertain'));
      expect(unresolvedReturn.saleId, equals(returnSaleId));
      expect(unresolvedReturn.items.first['sale_item_id'], equals(returnSaleLineId));
      expect(unresolvedReturn.items.first['quantity'], equals(1));
      expect(unresolvedReturn.items.first['restock_condition'], equals('available'));

      // Check balance and ledger before replaying return
      final balBeforeRetReplay =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balBeforeRetReplay['available_qty'], equals(16));
      final ledgerBeforeRetReplay =
          await queryPostgresLedgerCountForVariant(runVariantId);

      // Reconcile return with identical key
      debugPrint('[Process #2] Reconciling return via processSaleReturn with identical key...');
      final replayRetRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: returnSaleId,
        reason: unresolvedReturn.reason,
        idempotencyKey: returnOpId,
        items: unresolvedReturn.items,
      );
      expect(replayRetRes['success'], isTrue);
      expect(replayRetRes['return_id']?.toString(), equals(expectedReturnId));

      // Invariant: No duplicate restock or double refund liability!
      final balAfterRetReplay =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balAfterRetReplay['available_qty'],
          equals(balBeforeRetReplay['available_qty']));
      final ledgerAfterRetReplay =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(ledgerAfterRetReplay, equals(ledgerBeforeRetReplay));

      await PendingSaleOperationStore.instance.markReturnResolved(
        returnOpId,
        serverReturnId: expectedReturnId,
      );
      expect(
        PendingSaleOperationStore.instance
            .getReturnOperation(returnOpId)!
            .isConfirmed,
        isTrue,
      );

      // 7. Verify remaining return paths: damaged and none restock
      debugPrint('[Process #2] Verifying damaged and none restock dispositions...');
      final sale1Details = await salesRepo.getSaleWithDetails(
        saleId: runSaleId,
        businessId: targetBizId,
      );
      expect(sale1Details, isNotNull);
      final sale1LineId = sale1Details!.items.first.id;

      final retDamagedRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: runSaleId,
        reason: 'Damaged item return',
        idempotencyKey: 'ret_damaged_p2_${DateTime.now().millisecondsSinceEpoch}',
        items: [
          {
            'sale_item_id': sale1LineId,
            'variant_id': runVariantId,
            'quantity': 1,
            'restock_condition': 'damaged',
          }
        ],
      );
      expect(retDamagedRes['success'], isTrue);
      final balAfterDamaged =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balAfterDamaged['damaged_qty'], equals(1));
      expect(balAfterDamaged['available_qty'],
          equals(balAfterRetReplay['available_qty']));

      final retNoneRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: runSaleId,
        reason: 'Scrap item return',
        idempotencyKey: 'ret_none_p2_${DateTime.now().millisecondsSinceEpoch}',
        items: [
          {
            'sale_item_id': sale1LineId,
            'variant_id': runVariantId,
            'quantity': 1,
            'restock_condition': 'none',
          }
        ],
      );
      expect(retNoneRes['success'], isTrue);
      final balAfterNone =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balAfterNone['available_qty'],
          equals(balAfterDamaged['available_qty']));
      expect(
          balAfterNone['damaged_qty'], equals(balAfterDamaged['damaged_qty']));

      // 8. Capture final state
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: SalesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(
        tester,
        '04_sales_stage4_process2_final_completed_sales.png',
      );

      // 9. Final pilot invariants check
      expect(await queryPilotLedgerCount(), equals(47));
      expect(await queryPilotPoCount(), equals(22));
      expect(await queryPilotSalesCount(), equals(1));

      manifest['process2_completed'] = true;
      manifest['return_op_id'] = returnOpId;
      manifest['return_id'] = expectedReturnId;
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      debugPrint('===========================================================');
      debugPrint('STAGE 4 SALES WINDOWS PROCESS #2 COMPLETED SUCCESSFULLY!');
      debugPrint('Distinct Process Boundary: VERIFIED ($osPid1 != $osPid2)');
      debugPrint('===========================================================');
    },
  );
}
