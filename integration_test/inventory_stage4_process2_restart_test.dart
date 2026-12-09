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
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_history_view.dart';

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
      Directory('test_reports/inventory_stage4_real_persistence/screenshots');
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
      debugPrint('⚠️ [PROCESS #2 SCREENSHOT] RenderRepaintBoundary not found for $filename');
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

  Future<Map<String, dynamic>> queryPostgresBalance(String variantId, String locationId) async {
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
      debugPrint('STAGE 4 WINDOWS PROCESS #2 STARTING (NEW OS PROCESS)');
      debugPrint('OS PID: $osPid2');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Process Boundary Verification
      final manifestFile = File('test_reports/inventory_stage4_real_persistence/cold_restart_manifest.json');
      expect(manifestFile.existsSync(), isTrue, reason: 'Cold restart manifest must exist from Process 1');
      final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;

      final osPid1 = manifest['process1_pid'] as int;
      debugPrint('[Process Boundary Measurement]');
      debugPrint('  Process 1 OS PID: $osPid1');
      debugPrint('  Process 2 OS PID: $osPid2');
      expect(osPid2, isNot(equals(osPid1)), reason: 'Process 2 must execute in a distinct Windows OS process boundary with a different PID');

      manifest['process2_pid'] = osPid2;
      manifest['process2_timestamp'] = startTime;
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Pre-flight check: pilot ledger must remain 47 rows
      final pilotCountBefore = await queryPilotLedgerCount();
      expect(pilotCountBefore, equals(47), reason: 'Pilot ledger must be 47 rows');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Authenticate as Owner and restore business context
      debugPrint('[Process #2] Authenticating as Owner...');
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      final targetBizId = manifest['business_id'] as String;
      final runLocationId = manifest['location_id'] as String;
      final runVariantId = manifest['variant_id'] as String;
      final stockCountId = manifest['stock_count_id'] as String;
      final pendingOpId = manifest['pending_op_id'] as String;
      final committedOpId = manifest['committed_op_id'] as String;

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'sales.create',
        },
      );
      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      final inventoryRepo = InventoryRepository();
      final stockCountRepo = StockCountRepository();

      // -------------------------------------------------------------
      // TEST A: Authoritative Inventory Reload Verification
      // -------------------------------------------------------------
      debugPrint('[Process #2] Test A: Verifying Authoritative Inventory Reload...');
      // Balance before pending adjustment resolution: 100 receipt + 10 committed = 110
      final initialBalances = await inventoryRepo.getVariantBalances(
        variantId: runVariantId,
        locationId: runLocationId,
        businessId: targetBizId,
      );
      expect(initialBalances['available'], equals(110));
      expect(initialBalances['committed'], equals(0));
      expect(initialBalances['damaged'], equals(0));

      final pgInitialBal = await queryPostgresBalance(runVariantId, runLocationId);
      expect(pgInitialBal['available_qty'], equals(110));
      expect(pgInitialBal['committed_qty'], equals(0));
      expect(pgInitialBal['damaged_qty'], equals(0));
      debugPrint('  ✓ Test A PASSED: Balances match authoritative PostgreSQL reads (110 available)');

      // Render Inventory UI in Process 2
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: rootKey,
              child: InventoryPage(
                initialMode: InventoryPageMode.stockList,
                businessId: targetBizId,
                locationId: runLocationId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '02_stage4_process2_restarted_inventory_reload.png');

      // -------------------------------------------------------------
      // TEST B: Unfinished Stock Count Session Recovery
      // -------------------------------------------------------------
      debugPrint('[Process #2] Test B: Verifying Unfinished Stock Count Recovery...');
      final counts = await stockCountRepo.getStockCounts(
        locationId: runLocationId,
        status: 'in_progress',
      );
      expect(counts.any((c) => c.id == stockCountId), isTrue,
          reason: 'Unfinished stock count session must be discovered from PostgreSQL after restart');

      final targetCount = counts.firstWhere((c) => c.id == stockCountId);
      expect(targetCount.status, equals('in_progress'));

      final countLines = await stockCountRepo.getStockCountLines(countId: stockCountId);
      expect(countLines.isNotEmpty, isTrue);

      final variantLine = countLines.firstWhere((l) => l.variantId == runVariantId);
      expect(variantLine.countedQty, equals(95),
          reason: 'Saved counted line quantity (95) must be restored from PostgreSQL');

      // Confirm independent PostgreSQL state
      final pgCountStatus = await Process.run('docker', [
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
        "SELECT status FROM stock_counts WHERE id = '$stockCountId';",
      ]);
      expect(pgCountStatus.stdout.toString().trim(), equals('in_progress'));

      // Confirm no reconciliation was prematurely executed
      final pgReconLedger = await Process.run('docker', [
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
        "SELECT count(*) FROM inventory_ledger WHERE reference_type = 'stock_count' AND reference_id = '$stockCountId';",
      ]);
      expect(int.tryParse(pgReconLedger.stdout.toString().trim()) ?? 0, equals(0),
          reason: 'No reconciliation ledger entries must exist for unfinished stock count');
      debugPrint('  ✓ Test B PASSED: Unfinished count restored with saved line (95 units) and status in_progress');

      // Render Active Stock Count View in Process 2
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: rootKey,
              child: const ActiveStockCountView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '04_stage4_process2_recovered_count_session.png');

      // -------------------------------------------------------------
      // TEST C: Pending Adjustment Recovery & Idempotent Replay
      // -------------------------------------------------------------
      debugPrint('[Process #2] Test C: Verifying Pending Adjustment Recovery & Idempotent Replay...');
      final store = PendingStockOperationStore.instance;

      // 1. Recover previously dispatched unresolved operation from durable disk
      final recoveredPendingOp = store.getOperationById(pendingOpId);
      expect(recoveredPendingOp, isNotNull,
          reason: 'Previously dispatched unresolved operation must be discovered from disk upon restart');
      expect(recoveredPendingOp!.operationId, equals(pendingOpId),
          reason: 'Original UUID must be retained');
      expect(recoveredPendingOp.businessId, equals(targetBizId));
      expect(recoveredPendingOp.locationId, equals(runLocationId));
      expect(recoveredPendingOp.variantId, equals(runVariantId));
      expect(recoveredPendingOp.quantityDelta, equals(-5));
      expect(recoveredPendingOp.reason, equals('Damaged during inspection'));
      expect(recoveredPendingOp.isUnresolved, isTrue);

      // 2. Exact intent matching finds existing operation; prevents duplicate under fresh UUID
      final matchingOp = store.findMatchingExactIntent(
        businessId: targetBizId,
        userId: AuthService.instance.currentUser!.id,
        locationId: runLocationId,
        variantId: runVariantId,
        delta: -5,
        reason: 'Damaged during inspection',
      );
      expect(matchingOp, isNotNull);
      expect(matchingOp!.operationId, equals(pendingOpId),
          reason: 'Exact intent match must return the original pending operation UUID');

      // 3. Resolve the pending operation using the ORIGINAL UUID
      debugPrint('[Process #2] Resolving pending operation using original UUID ($pendingOpId)...');
      final resolveResult = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: -5,
        reason: 'Damaged during inspection',
        idempotencyKey: pendingOpId,
      );
      expect(resolveResult['variant_id'], equals(runVariantId));
      await store.markResolved(pendingOpId, isReplay: false);

      // 4. Verify post-resolution balance: 110 - 5 = 105
      final postResolveBal = await inventoryRepo.getVariantBalances(
        variantId: runVariantId,
        locationId: runLocationId,
        businessId: targetBizId,
      );
      expect(postResolveBal['available'], equals(105));
      final pgPostBal = await queryPostgresBalance(runVariantId, runLocationId);
      expect(pgPostBal['available_qty'], equals(105));

      // 5. Verify Idempotent Replay on committed operation (committedOpId)
      debugPrint('[Process #2] Verifying idempotent replay on committed operation ($committedOpId)...');
      final ledgerCountBeforeReplay = await queryPostgresLedgerCountForVariant(runVariantId);

      final replayResult = await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 10,
        reason: 'Bonus promotional replenishment',
        idempotencyKey: committedOpId,
      );
      expect(
        replayResult['is_replay'] == true ||
            replayResult['duplicate'] == true ||
            replayResult['idempotent_replay'] == true,
        isTrue,
        reason: 'Authoritative RPC must detect idempotent replay for previously committed operation',
      );

      final ledgerCountAfterReplay = await queryPostgresLedgerCountForVariant(runVariantId);
      expect(ledgerCountAfterReplay, equals(ledgerCountBeforeReplay),
          reason: 'Idempotent replay must NEVER insert duplicate ledger entries');
      expect(ledgerCountAfterReplay, equals(3),
          reason: 'Variant must have exactly 3 ledger rows: initial receipt (+100), bonus (+10), and resolved damage (-5)');
      debugPrint('  ✓ Test C PASSED: Pending operation recovered by UUID, resolved cleanly, and idempotent replay protected');

      // Render Stock History View in Process 2
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: rootKey,
              child: StockHistoryView(
                initialVariantId: runVariantId,
                initialLocationId: runLocationId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '03_stage4_process2_stock_history_ledger.png');

      // Final Pilot Ledger Invariant Check
      final pilotCountFinal = await queryPilotLedgerCount();
      expect(pilotCountFinal, equals(47), reason: 'Pilot ledger must remain exactly 47 rows');
      debugPrint('[Process #2] Verified: Pilot ledger preserved at exactly 47 rows.');

      debugPrint('===========================================================');
      debugPrint('STAGE 4 PROCESS #2 COMPLETED SUCCESSFULLY (PID: $osPid2)');
      debugPrint('===========================================================');
    },
  );
}
