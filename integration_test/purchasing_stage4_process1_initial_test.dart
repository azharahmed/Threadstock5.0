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
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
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
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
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
          '📸 [PROCESS #1 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [PROCESS #1 SCREENSHOT] Boundary not found for $filename');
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
    'STAGE 4 WINDOWS COLD RESTART — PROCESS #1 (PURCHASING PERSISTENCE & UNCERTAIN STAGING)',
    (tester) async {
      final osPid1 = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('STAGE 4 PURCHASING WINDOWS PROCESS #1 STARTING');
      debugPrint('OS PID: $osPid1');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Pre-flight check: pilot invariants must remain strictly preserved
      final initialPilotLedger = await queryPilotLedgerCount();
      expect(initialPilotLedger, equals(47), reason: 'Pilot ledger must be 47 rows');
      final initialPilotPo = await queryPilotPoCount();
      expect(initialPilotPo, equals(22), reason: 'Pilot POs must be 22 rows');
      final initialPilotSup = await queryPilotSupplierCount();
      expect(initialPilotSup, equals(1), reason: 'Pilot suppliers must be 1 row');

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
          'purchasing.view',
          'purchasing.manage',
          'purchasing.receive',
          'inventory.view',
          'inventory.manage',
          'locations.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      final purchasingRepo = PurchasingRepository();
      final supplierRepo = SupplierRepository();
      final locationRepo = LocationRepository();

      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      // 1. Setup run-owned synthetic Location
      final loc = await locationRepo.createLocation(
        name: 'Stage4 Purchasing Hub $runTimestamp',
        locationType: 'warehouse',
        businessId: targetBizId,
      );
      final runLocationId = loc.id;
      final runLocationName = loc.name;

      // 2. Setup run-owned synthetic Supplier
      final sup = await supplierRepo.createSupplier(
        businessId: targetBizId,
        name: 'Stage4 Atelier Supplier $runTimestamp',
        contactEmail: 'supplier.$runTimestamp@atelier.local',
        contactPhone: '+919876543210',
      );
      final runSupplierId = sup.id;
      final runSupplierName = sup.name;

      // 3. Target established variant
      const runVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

      final initialBalance = await queryPostgresBalance(runVariantId, runLocationId);
      final initialAvailable = initialBalance['available_qty'] ?? 0;
      final initialLedgerCount = await queryPostgresLedgerCountForVariant(runVariantId);

      // 4. Create Purchase Order with 10 units
      final poMap = await purchasingRepo.createPurchaseOrder(
        businessId: targetBizId,
        supplierId: runSupplierId,
        destinationLocationId: runLocationId,
        poNumber: 'PO-S4-RST-$runTimestamp',
        status: 'ordered',
        lines: [
          {
            'variant_id': runVariantId,
            'quantity': 10,
            'unit_cost_cents': 200000,
          }
        ],
      );
      final runPoId = poMap['id'] as String;
      final runPoNumber = poMap['po_number'] as String;

      final lineRow = await client
          .from('purchase_order_lines')
          .select('id')
          .eq('purchase_order_id', runPoId)
          .single();
      final runLineId = lineRow['id'] as String;

      // 5. Mount UI and capture initial PO state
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
      await captureScreen(tester, '01_purchasing_stage4_process1_initial_po.png');

      // 6. STAGE LOST-RESPONSE UNCERTAIN RECEIPT (4 units)
      final receiptOpId = PendingPurchaseOrderReceiptStore.generateOperationId();

      // Durably record in store BEFORE dispatch
      await PendingPurchaseOrderReceiptStore.instance.recordInFlight(
        operationId: receiptOpId,
        businessId: targetBizId,
        userId: AuthService.instance.currentUser?.id ?? '',
        purchaseOrderId: runPoId,
        destinationLocationId: runLocationId,
        items: [
          {'lineId': runLineId, 'quantity': 4}
        ],
      );

      // Dispatch receipt mutation to PostgreSQL
      debugPrint('[Process #1] Dispatching receipt mutation (4 units)...');
      final rpcRes = await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: runPoId,
        idempotencyKey: receiptOpId,
        items: [
          ReceivePurchaseOrderLineInput(lineId: runLineId, quantity: 4),
        ],
      );
      expect(rpcRes.success, isTrue);

      // Simulate lost network response / unhandled process crash before acknowledgment:
      // Mark as uncertain in durable store
      await PendingPurchaseOrderReceiptStore.instance.markUncertain(
        receiptOpId,
        'Simulated network drop / connection reset before acknowledgment',
      );

      // Re-render UI to capture amber warning banner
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
        '02_purchasing_stage4_process1_uncertain_receipt_staged.png',
      );

      // Verify PostgreSQL committed state
      final afterRecBalance = await queryPostgresBalance(runVariantId, runLocationId);
      expect(afterRecBalance['available_qty'], equals(initialAvailable + 4));
      final afterRecLedger = await queryPostgresLedgerCountForVariant(runVariantId);
      expect(afterRecLedger, equals(initialLedgerCount + 1));

      // 7. Write cold restart manifest
      final manifestDir =
          Directory('test_reports/purchasing_stage4_real_persistence');
      if (!manifestDir.existsSync()) {
        manifestDir.createSync(recursive: true);
      }
      final manifestFile = File('${manifestDir.path}/cold_restart_manifest.json');
      final manifestData = {
        'process1_pid': osPid1,
        'process1_timestamp': startTime,
        'executable_path': exePath,
        'business_id': targetBizId,
        'location_id': runLocationId,
        'location_name': runLocationName,
        'supplier_id': runSupplierId,
        'supplier_name': runSupplierName,
        'po_id': runPoId,
        'po_number': runPoNumber,
        'po_line_id': runLineId,
        'variant_id': runVariantId,
        'receipt_op_id': receiptOpId,
        'initial_available_qty': initialAvailable,
        'initial_ledger_count': initialLedgerCount,
      };
      manifestFile.writeAsStringSync(jsonEncode(manifestData));

      debugPrint('[Process #1] Successfully staged uncertain receipt.');
      debugPrint('[Process #1] Manifest written: ${manifestFile.path}');
      debugPrint('===========================================================');
      debugPrint('STAGE 4 PURCHASING WINDOWS PROCESS #1 COMPLETED — TERMINATING');
      debugPrint('===========================================================');
    },
  );
}
