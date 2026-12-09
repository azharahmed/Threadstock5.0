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
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';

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
      Directory('test_reports/inventory_stage6_real_ui/screenshots');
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
          '📸 [STAGE 6 PROCESS #2 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 PROCESS #2 SCREENSHOT] RenderRepaintBoundary not found for $filename');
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

  testWidgets(
    'INVENTORY STAGE 6 PROCESS #2: COLD RELAUNCH, DURABLE RECOVERY & IDEMPOTENT RECONCILIATION',
    (tester) async {
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed by 0.00')) {
          debugPrint('Ignoring subpixel layout rounding artifact (<0.01px): ${details.exceptionAsString()}');
          return;
        }
        originalOnError?.call(details);
      };

      final osPid2 = pid;
      final startTime2 = DateTime.now().toIso8601String();
      debugPrint('===========================================================');
      debugPrint('THREADSTOCK 5.0 INVENTORY STAGE 6 — PROCESS #2 (PID: $osPid2)');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Read Cold Restart Manifest from Process #1
      final manifestFile = File(
        'test_reports/inventory_stage6_real_ui/cold_restart_manifest.json',
      );
      expect(manifestFile.existsSync(), isTrue,
          reason: 'Cold restart manifest from Process #1 must exist');

      final manifestJson =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final osPid1 = manifestJson['process1_pid'] as int;
      final stagedDamagedOpId = manifestJson['staged_damaged_op_id'] as String;
      final stagedAdjOpId = manifestJson['staged_adj_op_id'] as String;
      final synthBizId = manifestJson['synthetic_business_id'] as String;
      final synthLocA = manifestJson['location_a_id'] as String;
      final synthVarTrench = manifestJson['variant_trench_id'] as String;

      debugPrint('[STAGE 6 PROCESS #2] Process 1 PID: $osPid1');
      debugPrint('[STAGE 6 PROCESS #2] Current Process 2 PID: $osPid2');
      expect(osPid2, isNot(equals(osPid1)),
          reason: 'Process 2 must run as a distinct native OS process boundary');

      // 2. Strict Invariant: Check Pilot Ledger Count before mutations
      final pilotCountStart = await queryPilotLedgerCount();
      expect(pilotCountStart, equals(47),
          reason: 'Pilot ledger count must remain exactly 47');

      // 3. Initialize Supabase and authenticate
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      // Set Owner role permissions
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'purchasing.view',
          'transfers.view',
          'customers.view',
          'settings.view',
          'team.view',
        },
      );

      // Restore synthetic business context
      CurrentBusinessService.instance.setCurrentBusinessId(synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(synthLocA);

      // 4. Verify durable persistence across process restart
      // PendingStockOperationStore loads from disk on first access in the fresh process
      final unresolvedDamaged = PendingStockOperationStore.instance
          .getUnresolvedForDamagedStock(synthBizId);
      expect(unresolvedDamaged, isNotEmpty,
          reason: 'Unresolved damaged operations must survive process restart');
      expect(
        unresolvedDamaged.any((op) => op.operationId == stagedDamagedOpId),
        isTrue,
        reason: 'Original staged UUID must survive process restart intact',
      );

      // =======================================================================
      // SCREENSHOT 24: RESTARTED APP WITH UNRESOLVED RECOVERY BANNER
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 24: Restarted App Unresolved Recovery Banner ---');
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: DamagedStockView(
                businessId: synthBizId,
                initialLocationId: synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '24_stage6_process2_restarted_recovery_banner.png');

      // 5. Reconcile through authorized backend RPC with exact idempotency key
      debugPrint('\n--- Executing Idempotent Reconciliation via RPC ---');
      final invRepo = InventoryRepository();

      // First dispatch with original UUID
      final res1 = await invRepo.recordDamagedStock(
        businessId: synthBizId,
        locationId: synthLocA,
        variantId: synthVarTrench,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Water spot defect quarantine (Reconciliation)',
        referenceType: 'damaged_stock',
        idempotencyKey: stagedDamagedOpId,
      );
      expect(res1['success'], isTrue);

      // Mark operation resolved in store
      await PendingStockOperationStore.instance.markResolved(
        stagedDamagedOpId,
        isReplay: res1['idempotent_replay'] == true,
      );

      // Re-run second dispatch with SAME UUID to verify idempotent replay safety
      final res2 = await invRepo.recordDamagedStock(
        businessId: synthBizId,
        locationId: synthLocA,
        variantId: synthVarTrench,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Water spot defect quarantine (Reconciliation)',
        referenceType: 'damaged_stock',
        idempotencyKey: stagedDamagedOpId,
      );
      expect(res2['success'], isTrue);
      expect(res2['idempotent_replay'], isTrue,
          reason: 'Migration 065 must return idempotent_replay: true on replay');

      // 6. Verify zero duplicate ledger rows in PostgreSQL for this idempotency key
      final ledgerCheck = await Process.run('docker', [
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
        "SELECT count(*) FROM inventory_ledger WHERE idempotency_key = '$stagedDamagedOpId' AND business_id = '$synthBizId';",
      ]);
      final ledgerRowCount = int.tryParse(ledgerCheck.stdout.toString().trim()) ?? -1;
      expect(ledgerRowCount, equals(1),
          reason: 'Exactly one immutable ledger row must exist for idempotency key $stagedDamagedOpId');

      // Also mark the second staged adjustment operation resolved to clean up store
      await PendingStockOperationStore.instance.markResolved(
        stagedAdjOpId,
        isReplay: false,
      );

      // Update manifest with Process #2 results
      manifestJson['process2_pid'] = osPid2;
      manifestJson['process2_timestamp'] = startTime2;
      manifestJson['reconciled_op_id'] = stagedDamagedOpId;
      manifestJson['ledger_rows_for_key'] = ledgerRowCount;
      manifestJson['idempotent_replay_verified'] = true;
      manifestFile.writeAsStringSync(jsonEncode(manifestJson));

      // 7. Strict Invariant: Final check of Pilot Ledger Count
      final finalPilotLedgerCount = await queryPilotLedgerCount();
      expect(finalPilotLedgerCount, equals(47),
          reason: 'Pilot ledger count must remain exactly 47 after all tests');

      debugPrint('===========================================================');
      debugPrint('PROCESS #2 COMPLETE — COLD RESTART RECOVERY VERIFIED');
      debugPrint('===========================================================');
    },
  );
}
