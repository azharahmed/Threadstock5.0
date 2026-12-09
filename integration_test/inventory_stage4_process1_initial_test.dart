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
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';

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
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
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
          '📸 [PROCESS #1 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [PROCESS #1 SCREENSHOT] RenderRepaintBoundary not found for $filename');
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

  testWidgets(
    'STAGE 4 WINDOWS COLD RESTART — PROCESS #1 (INITIALIZE, MUTATE & PRE-RESTART STAGING)',
    (tester) async {
      final osPid1 = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('STAGE 4 WINDOWS PROCESS #1 STARTING');
      debugPrint('OS PID: $osPid1');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Pre-flight check: pilot ledger must remain 47 rows
      final initialPilotCount = await queryPilotLedgerCount();
      expect(initialPilotCount, equals(47), reason: 'Pilot ledger must be 47 rows');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Authenticate as Owner
      debugPrint('[Process #1] Authenticating as Owner...');
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'sales.create',
          'locations.manage',
          'settings.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      final inventoryRepo = InventoryRepository();
      final locationRepo = LocationRepository();
      final stockCountRepo = StockCountRepository();

      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      // 1. Setup run-owned synthetic Location via LocationRepository
      final loc = await locationRepo.createLocation(
        name: 'Stage4 Restart Vault $runTimestamp',
        locationType: 'warehouse',
        businessId: targetBizId,
      );
      final runLocationId = loc.id;
      final runLocationName = loc.name;

      // 2. Setup run-owned synthetic Product & Variant
      final productRes = await client
          .from('products')
          .insert({
            'business_id': targetBizId,
            'name': 'Stage4 Restart Silk Tunic $runTimestamp',
            'status': 'active',
            'track_stock_levels': true,
          })
          .select('id, name')
          .single();
      final runProductId = productRes['id'] as String;
      final runProductName = productRes['name'] as String;

      final variantRes = await client
          .from('product_variants')
          .insert({
            'product_id': runProductId,
            'sku': 'SKU-RST-$runTimestamp',
            'barcode': 'BC-RST-$runTimestamp',
            'retail_price_cents': 15000,
            'cost_price_cents': 7500,
            'status': 'active',
          })
          .select('id, sku')
          .single();
      final runVariantId = variantRes['id'] as String;
      final runVariantSku = variantRes['sku'] as String;

      // -------------------------------------------------------------
      // TEST A SETUP: Initial Authoritative Stock Receipt
      // -------------------------------------------------------------
      debugPrint('[Process #1] Posting initial authoritative stock (+100)...');
      final receiptOpId = InventoryRepository.generateOperationId();
      await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 100,
        reason: 'Stage 4 cold restart initial stock receipt',
        idempotencyKey: receiptOpId,
      );

      // Verify balances via repository
      final repoBal = await inventoryRepo.getVariantBalances(
        variantId: runVariantId,
        locationId: runLocationId,
        businessId: targetBizId,
      );
      expect(repoBal['available'], equals(100));
      expect(repoBal['committed'], equals(0));
      expect(repoBal['damaged'], equals(0));

      // Independently query PostgreSQL
      final pgBal = await queryPostgresBalance(runVariantId, runLocationId);
      expect(pgBal['available_qty'], equals(100));
      expect(pgBal['committed_qty'], equals(0));
      expect(pgBal['damaged_qty'], equals(0));

      // -------------------------------------------------------------
      // TEST B SETUP: Unfinished Stock Count Session
      // -------------------------------------------------------------
      debugPrint('[Process #1] Starting stock count session...');
      final countRes = await stockCountRepo.startStockCount(
        locationId: runLocationId,
        countType: 'full',
        notes: 'Stage 4 cold restart unfinished count test',
      );
      final countSessionId = countRes['count_id'] as String;
      expect(countSessionId, isNotEmpty);

      // Save one counted line with 95 units in PostgreSQL (simulating in-progress count)
      await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-c',
        "UPDATE stock_count_lines SET counted_qty = 95, status = 'counted' WHERE count_id = '$countSessionId' AND variant_id = '$runVariantId';",
      ]);

      // Confirm unfinished status in PostgreSQL
      final countStatusRes = await Process.run('docker', [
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
        "SELECT status FROM stock_counts WHERE id = '$countSessionId';",
      ]);
      expect(countStatusRes.stdout.toString().trim(), equals('in_progress'));

      // -------------------------------------------------------------
      // TEST C SETUP: Pending Adjustment Recovery
      // -------------------------------------------------------------
      final pendingOpId = InventoryRepository.generateOperationId();
      final pendingOp = PendingStockOperation(
        operationId: pendingOpId,
        businessId: targetBizId,
        userId: AuthService.instance.currentUser!.id,
        locationId: runLocationId,
        variantId: runVariantId,
        sku: runVariantSku,
        productName: runProductName,
        quantityDelta: -5,
        expectedCurrentQty: 100,
        reason: 'Damaged during inspection',
        dispatchedAt: DateTime.now(),
        status: PendingOperationStatus.inFlight,
      );

      // Persist locally before dispatch
      await PendingStockOperationStore.instance.recordInFlight(pendingOp);
      // Mark uncertain simulating a socket failure / interrupted response
      await PendingStockOperationStore.instance.markUncertain(
        pendingOpId,
        error: 'SocketException: Connection reset by peer during dispatch',
      );

      // Also record a committed operation to verify idempotent replay on restart
      final committedOpId = InventoryRepository.generateOperationId();
      await inventoryRepo.adjustStock(
        businessId: targetBizId,
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 10,
        reason: 'Bonus promotional replenishment',
        idempotencyKey: committedOpId,
      );
      final committedOp = PendingStockOperation(
        operationId: committedOpId,
        businessId: targetBizId,
        userId: AuthService.instance.currentUser!.id,
        locationId: runLocationId,
        variantId: runVariantId,
        sku: runVariantSku,
        productName: runProductName,
        quantityDelta: 10,
        expectedCurrentQty: 100,
        reason: 'Bonus promotional replenishment',
        dispatchedAt: DateTime.now(),
        status: PendingOperationStatus.confirmedPosted,
      );
      await PendingStockOperationStore.instance.recordInFlight(committedOp);
      await PendingStockOperationStore.instance.markResolved(committedOpId, isReplay: false);

      // Render UI to take baseline screenshot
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
      await captureScreen(tester, '01_stage4_process1_inventory_initial_balance.png');

      // -------------------------------------------------------------
      // WRITE COLD RESTART MANIFEST FOR PROCESS #2
      // -------------------------------------------------------------
      final manifestFile = File('test_reports/inventory_stage4_real_persistence/cold_restart_manifest.json');
      if (!manifestFile.parent.existsSync()) {
        manifestFile.parent.createSync(recursive: true);
      }
      final manifest = {
        'process1_pid': osPid1,
        'process1_timestamp': startTime,
        'executable_path': exePath,
        'business_id': targetBizId,
        'location_id': runLocationId,
        'location_name': runLocationName,
        'product_id': runProductId,
        'product_name': runProductName,
        'variant_id': runVariantId,
        'variant_sku': runVariantSku,
        'receipt_op_id': receiptOpId,
        'stock_count_id': countSessionId,
        'stock_count_counted_qty': 95,
        'pending_op_id': pendingOpId,
        'pending_op_delta': -5,
        'pending_op_reason': 'Damaged during inspection',
        'committed_op_id': committedOpId,
      };
      manifestFile.writeAsStringSync(jsonEncode(manifest));
      debugPrint('[Process #1] Cold restart manifest written: ${manifestFile.path}');

      // Pilot ledger check at exit of Process 1
      final endPilotCount = await queryPilotLedgerCount();
      expect(endPilotCount, equals(47), reason: 'Pilot ledger must remain 47 rows throughout');

      debugPrint('===========================================================');
      debugPrint('STAGE 4 PROCESS #1 COMPLETED CLEANLY (PID: $osPid1)');
      debugPrint('===========================================================');
    },
  );
}
