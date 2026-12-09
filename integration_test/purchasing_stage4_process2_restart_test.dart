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
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';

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

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/purchasing_stage4_real_persistence/screenshots');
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

  Future<int> queryPilotSupplierCount() async {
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
      "SELECT count(*) FROM suppliers WHERE business_id = '$pilotBizId';",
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
      debugPrint('STAGE 4 PURCHASING WINDOWS PROCESS #2 STARTING (NEW OS PROCESS)');
      debugPrint('OS PID: $osPid2');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Process Boundary Verification
      final manifestFile = File(
          'test_reports/purchasing_stage4_real_persistence/cold_restart_manifest.json');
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
      expect(pilotLedgerBefore, equals(47), reason: 'Pilot ledger must be 47 rows');
      final pilotPoBefore = await queryPilotPoCount();
      expect(pilotPoBefore, equals(22), reason: 'Pilot POs must be 22 rows');
      final pilotSupBefore = await queryPilotSupplierCount();
      expect(pilotSupBefore, equals(1), reason: 'Pilot suppliers must be 1 row');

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
      final runPoId = manifest['po_id'] as String;
      final runLineId = manifest['po_line_id'] as String;
      final runVariantId = manifest['variant_id'] as String;
      final receiptOpId = manifest['receipt_op_id'] as String;
      final initialAvailable = manifest['initial_available_qty'] as int;
      final initialLedgerCount = manifest['initial_ledger_count'] as int;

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

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      // 2. Render UI and capture recovered PO state
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: PurchasingPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(
        tester,
        '03_purchasing_stage4_process2_restarted_recovery_banner.png',
      );

      // 3. RECOVER UNRESOLVED RECEIPT FROM DISK
      final recoveredOp =
          PendingPurchaseOrderReceiptStore.instance.getUnresolvedForPo(
        purchaseOrderId: runPoId,
        businessId: targetBizId,
      );

      expect(recoveredOp, isNotNull,
          reason:
              'Pending receipt operation must survive process termination and reload from disk.');
      expect(recoveredOp!.operationId, equals(receiptOpId),
          reason: 'Recovered UUID must match the exact UUID generated in Process 1.');
      expect(recoveredOp.totalUnits, equals(4));

      // 4. REPLAY RECONCILIATION VIA AUTHORITATIVE BACKEND RPC
      debugPrint(
        '[Process #2] Replaying receipt reconciliation with recovered UUID ($receiptOpId)...',
      );
      final purchasingRepo = PurchasingRepository();
      final replayRes = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: runPoId,
        idempotencyKey: recoveredOp.operationId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: runLineId, quantity: 4),
        ],
      );

      expect(replayRes.success, isTrue);
      expect(replayRes.idempotentReplay, isTrue,
          reason:
              'Backend PostgreSQL function must detect already-committed idempotency key and return replay: true.');

      // 5. VERIFY DATABASE EXACTLY-ONCE INVARIANTS (NO DOUBLE-POSTING)
      final balanceAfterReplay =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(balanceAfterReplay['available_qty'], equals(initialAvailable + 4),
          reason: 'Available stock must increase by exactly 4 units, not 8.');

      final ledgerAfterReplay =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(ledgerAfterReplay, equals(initialLedgerCount + 1),
          reason: 'Idempotent replay must NOT create a duplicate ledger entry.');

      // Mark resolved in store
      await PendingPurchaseOrderReceiptStore.instance.markResolved(receiptOpId);
      expect(
        PendingPurchaseOrderReceiptStore.instance.getUnresolvedForPo(
          purchaseOrderId: runPoId,
          businessId: targetBizId,
        ),
        isNull,
        reason: 'Operation must transition to resolved and leave unresolved queue.',
      );

      // 6. EXECUTE SECOND LEGITIMATE RECEIPT (6 units) WITH FRESH UUID TO COMPLETE PO
      final finalReceiptOpId =
          PendingPurchaseOrderReceiptStore.generateOperationId();
      expect(finalReceiptOpId, isNot(equals(receiptOpId)),
          reason: 'Independent subsequent receipt must generate a fresh UUID.');

      debugPrint(
        '[Process #2] Dispatching final receipt (6 units) with fresh UUID ($finalReceiptOpId)...',
      );
      final finalRes = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: runPoId,
        idempotencyKey: finalReceiptOpId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: runLineId, quantity: 6),
        ],
      );

      expect(finalRes.success, isTrue);
      expect(finalRes.idempotentReplay, isFalse);

      // 7. VERIFY COMPLETED PO IN POSTGRESQL
      final finalPo = await client
          .from('purchase_orders')
          .select()
          .eq('id', runPoId)
          .single();
      expect(finalPo['status'], equals('received'));

      final finalLine = await client
          .from('purchase_order_lines')
          .select()
          .eq('id', runLineId)
          .single();
      expect(finalLine['received_quantity'], equals(10));

      final finalBalance = await queryPostgresBalance(runVariantId, runLocationId);
      expect(finalBalance['available_qty'], equals(initialAvailable + 10),
          reason: 'Cumulative physical inventory must increase by exactly 10 units total.');

      final finalLedgerCount =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(finalLedgerCount, equals(initialLedgerCount + 2),
          reason: 'Exactly 2 total ledger rows must exist for the 2 legitimate receipts.');

      // 8. Re-render UI and capture final completed state
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: PurchasingPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(
        tester,
        '04_purchasing_stage4_process2_final_received_completed.png',
      );

      // 9. Post-flight check: pilot invariants must remain strictly preserved
      final pilotLedgerAfter = await queryPilotLedgerCount();
      expect(pilotLedgerAfter, equals(47), reason: 'Pilot ledger corrupted!');
      final pilotPoAfter = await queryPilotPoCount();
      expect(pilotPoAfter, equals(22), reason: 'Pilot POs corrupted!');
      final pilotSupAfter = await queryPilotSupplierCount();
      expect(pilotSupAfter, equals(1), reason: 'Pilot suppliers corrupted!');

      manifest['process2_status'] = 'SUCCESS';
      manifest['final_balance_available'] = finalBalance['available_qty'];
      manifest['final_ledger_count'] = finalLedgerCount;
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      debugPrint('===========================================================');
      debugPrint('STAGE 4 PURCHASING WINDOWS PROCESS #2 COMPLETED SUCCESSFULLY');
      debugPrint('===========================================================');
    },
  );
}
