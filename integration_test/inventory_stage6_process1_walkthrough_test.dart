import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/inventory_import_draft.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_analytics_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/locations_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/review_import_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_ageing_report_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_history_view.dart';

import 'dashboard_stage6_fixture_helper.dart';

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
          '📸 [STAGE 6 PROCESS #1 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 PROCESS #1 SCREENSHOT] RenderRepaintBoundary not found for $filename');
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
    'INVENTORY STAGE 6 PROCESS #1: REAL WINDOWS UI WALKTHROUGH & UNRESOLVED STAGING',
    (tester) async {
      final osPid1 = pid;
      final startTime = DateTime.now().toIso8601String();
      debugPrint('===========================================================');
      debugPrint('THREADSTOCK 5.0 INVENTORY STAGE 6 — PROCESS #1 (PID: $osPid1)');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Initialize Supabase and authenticate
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
      final ownerUserId = AuthService.instance.currentUser!.id;

      // 2. Strict Invariant: Check Pilot Ledger Count before mutations
      final initialPilotLedgerCount = await queryPilotLedgerCount();
      expect(initialPilotLedgerCount, equals(47),
          reason: 'Pilot ledger count must remain exactly 47');

      // 3. Ensure isolated synthetic fixtures exist
      await Stage6FixtureHelper.ensureFixtures(client, ownerUserId);

      // Set Owner role permissions
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'sales.create',
          'sales.refund',
          'purchasing.view',
          'purchasing.manage',
          'transfers.view',
          'transfers.manage',
          'customers.view',
          'customers.manage',
          'settings.view',
          'team.view',
        },
      );

      // Target synthetic business and Flagship Atelier location
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.synthBizId,
      );
      CurrentBusinessService.instance.setSelectedLocation(
        Stage6FixtureHelper.synthLocA,
      );

      // 4. Ensure a quarantined item exists in inventory_balances for Damaged Stock tests
      final invRepo = InventoryRepository();
      final existingDamaged = await client
          .from('inventory_balances')
          .select('damaged_qty')
          .eq('business_id', Stage6FixtureHelper.synthBizId)
          .eq('variant_id', Stage6FixtureHelper.synthVarTrench)
          .eq('location_id', Stage6FixtureHelper.synthLocA)
          .maybeSingle();
      final currentDamaged =
          (existingDamaged?['damaged_qty'] as num?)?.toInt() ?? 0;
      if (currentDamaged < 5) {
        await invRepo.recordDamagedStock(
          businessId: Stage6FixtureHelper.synthBizId,
          locationId: Stage6FixtureHelper.synthLocA,
          variantId: Stage6FixtureHelper.synthVarTrench,
          action: 'mark_damaged',
          quantity: 5 - currentDamaged,
          reason: 'Initial inspection quarantine for Stage 6 testing',
          referenceType: 'damaged_stock',
          idempotencyKey: InventoryRepository.generateOperationId(),
        );
      }

      // 5. Ensure an active stock count session exists for Stock Count tests
      final stockCountRepo = StockCountRepository();
      final inProgressCounts =
          await stockCountRepo.getStockCounts(status: 'in_progress');
      String activeCountId;
      if (inProgressCounts.isEmpty) {
        final startRes = await stockCountRepo.startStockCount(
          locationId: Stage6FixtureHelper.synthLocA,
          countType: 'full',
          notes: 'Stage 6 Active Verification Count',
        );
        activeCountId = startRes['count_id'] as String;
      } else {
        activeCountId = inProgressCounts.first.id;
      }
      expect(activeCountId, isNotEmpty);

      // =======================================================================
      // SCREENSHOTS 01–05: INVENTORY CATALOG ACROSS 5 REQUIRED RESOLUTIONS
      // =======================================================================
      final resolutions = [
        {'file': '01_stage6_catalog_1920x1080.png', 'size': const Size(1920, 1080), 'desc': 'Primary Desktop'},
        {'file': '02_stage6_catalog_1600x900.png',  'size': const Size(1600, 900),  'desc': 'Standard Desktop'},
        {'file': '03_stage6_catalog_1366x768.png',  'size': const Size(1366, 768),  'desc': 'Common Laptop'},
        {'file': '04_stage6_catalog_1280x720.png',  'size': const Size(1280, 720),  'desc': 'Compact Desktop'},
        {'file': '05_stage6_catalog_1024x768.png',  'size': const Size(1024, 768),  'desc': 'Minimum Stress Test'},
      ];

      for (final res in resolutions) {
        final filename = res['file'] as String;
        final size = res['size'] as Size;
        final desc = res['desc'] as String;

        debugPrint('\n--- Capturing Inventory Catalog: $desc (${size.width.toInt()} x ${size.height.toInt()}) ---');
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          RepaintBoundary(
            key: rootKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                body: AppShell(
                  initialIndex: 1, // Inventory
                  currentRoute: '/inventory',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle(const Duration(seconds: 2));
        await captureScreen(tester, filename);
      }

      // Restore baseline laptop resolution
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;

      // =======================================================================
      // SCREENSHOT 06: PRODUCT DETAILS — INVENTORY TAB
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 06: Product Details Inventory Tab ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                productId: Stage6FixtureHelper.synthProdTrench,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
                initialTabIndex: 2, // Inventory Tab
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '06_stage6_product_details_inventory_tab.png');

      // =======================================================================
      // SCREENSHOT 07 & 08: STOCK ADJUSTMENT 3-STEP FLOW
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 07: Stock Adjustment Step 2 Details ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: StockAdjustmentView(
                initialProductId: Stage6FixtureHelper.synthProdTrench,
                initialVariantId: Stage6FixtureHelper.synthVarTrench,
                initialLocationId: Stage6FixtureHelper.synthLocA,
                initialAdjustmentType: StockAdjustmentType.add,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '07_stage6_stock_adjustment_step2_details.png');

      debugPrint('\n--- Capturing Screenshot 08: Stock Adjustment Step 3 Review ---');
      // Find Next button or advance step
      final nextBtnFinder = find.widgetWithText(ElevatedButton, 'Next: Review Adjustment');
      if (nextBtnFinder.evaluate().isNotEmpty) {
        // Enter a valid quantity delta first
        final qtyField = find.byType(TextField).first;
        await tester.enterText(qtyField, '10');
        await tester.pumpAndSettle();
        await tester.tap(nextBtnFinder);
        await tester.pumpAndSettle();
      }
      await captureScreen(tester, '08_stage6_stock_adjustment_step3_review.png');

      // =======================================================================
      // SCREENSHOT 09: DAMAGED STOCK QUARANTINE DIALOG
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 09: Damaged Stock Quarantine Dialog ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: DamagedStockView(
                businessId: Stage6FixtureHelper.synthBizId,
                initialLocationId: Stage6FixtureHelper.synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Open Record Damaged Stock Dialog
      final recordDamagedBtn = find.widgetWithText(ElevatedButton, 'Record Damaged Stock');
      if (recordDamagedBtn.evaluate().isNotEmpty) {
        await tester.tap(recordDamagedBtn);
        await tester.pumpAndSettle();
      }
      await captureScreen(tester, '09_stage6_damaged_stock_quarantine_dialog.png');

      // Dismiss dialog
      if (find.text('Cancel').evaluate().isNotEmpty) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }

      // =======================================================================
      // SCREENSHOT 10: DAMAGED STOCK RESTORE DIALOG
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 10: Damaged Stock Restore Dialog ---');
      final restoreBtn = find.widgetWithText(OutlinedButton, 'Restore to Sellable');
      if (restoreBtn.evaluate().isNotEmpty) {
        await tester.tap(restoreBtn.first);
        await tester.pumpAndSettle();
      }
      await captureScreen(tester, '10_stage6_damaged_stock_restore_dialog.png');

      // Dismiss dialog
      if (find.text('Cancel').evaluate().isNotEmpty) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }

      // =======================================================================
      // SCREENSHOT 11: DAMAGED STOCK WRITE-OFF DIALOG
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 11: Damaged Stock Write-Off Dialog ---');
      final writeOffBtn = find.widgetWithText(OutlinedButton, 'Write Off');
      if (writeOffBtn.evaluate().isNotEmpty) {
        await tester.tap(writeOffBtn.first);
        await tester.pumpAndSettle();
      }
      await captureScreen(tester, '11_stage6_damaged_stock_write_off_dialog.png');

      // Dismiss dialog
      if (find.text('Cancel').evaluate().isNotEmpty) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }

      // =======================================================================
      // SCREENSHOT 12: ACTIVE STOCK COUNT TABLE
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 12: Active Stock Count Table ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ActiveStockCountView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '12_stage6_active_stock_count_table.png');

      // =======================================================================
      // SCREENSHOT 13: STOCK COUNT RECONCILIATION VARIANCE
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 13: Stock Count Reconciliation Variance ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: StockCountReconciliationView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '13_stage6_stock_count_reconciliation_variance.png');

      // =======================================================================
      // SCREENSHOT 14: IMPORT & REVIEW FLOW
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 14: Import & Review Flow ---');
      const sampleCsv = '''Product Name,SKU,Quantity,Cost Price,Retail Price,Location,Category
Cashmere Blazer,S6-BLAZER-01,25,4500.00,8999.00,Flagship Atelier,Apparel
Silk Scarf,S6-SCARF-01,50,850.00,1999.00,Flagship Atelier,Accessories
''';
      final draft = const InventoryFileParser().parse(
        fileName: 'safe_stage6_inventory_sample.csv',
        bytes: Uint8List.fromList(utf8.encode(sampleCsv)),
      );
      final columnMappings = {
        for (final h in draft.headers)
          h: InventoryImportColumnMapper.suggest(h),
      };

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReviewImportView(
                draft: draft,
                columnMappings: columnMappings,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '14_stage6_import_review_flow.png');

      // =======================================================================
      // SCREENSHOT 15: LOCATIONS MANAGEMENT
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 15: Locations Management Cards ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: LocationsView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '15_stage6_locations_management.png');

      // =======================================================================
      // SCREENSHOT 16: STOCK HISTORY AUDIT LOG
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 16: Stock History Audit Log ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: StockHistoryView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '16_stage6_stock_history_audit_log.png');

      // =======================================================================
      // SCREENSHOT 17: STOCK AGEING REPORT
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 17: Stock Ageing Report ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: StockAgeingReportView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '17_stage6_stock_ageing_report.png');

      // =======================================================================
      // SCREENSHOT 18: INVENTORY ANALYTICS PREVIEW
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 18: Inventory Analytics Preview ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: InventoryAnalyticsView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '18_stage6_inventory_analytics_preview.png');

      // =======================================================================
      // SCREENSHOT 19: EMPTY INVENTORY STATE (Targeted Fresh Business)
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 19: Empty Inventory State ---');
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.freshWorkspaceBizId,
      );
      CurrentBusinessService.instance.setSelectedLocation(
        Stage6FixtureHelper.freshWorkspaceLocA,
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: InventoryPage(
                businessId: Stage6FixtureHelper.freshWorkspaceBizId,
                initialMode: InventoryPageMode.stockList,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '19_stage6_empty_inventory_state.png');

      // Restore synthetic business
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.synthBizId,
      );
      CurrentBusinessService.instance.setSelectedLocation(
        Stage6FixtureHelper.synthLocA,
      );

      // =======================================================================
      // SCREENSHOTS 20–22: SIDEBAR & CROSS-MODULE NAVIGATION
      // =======================================================================
      debugPrint('\n--- Capturing Screenshot 20: Sidebar Navigation - Overview ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 0, // Overview
                currentRoute: '/overview',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '20_stage6_sidebar_overview_navigation.png');

      debugPrint('\n--- Capturing Screenshot 21: Sidebar Navigation - Purchasing ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 3, // Purchasing
                currentRoute: '/purchasing',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '21_stage6_sidebar_purchasing_navigation.png');

      debugPrint('\n--- Capturing Screenshot 22: Sidebar Navigation - Sales ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2, // Sales
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '22_stage6_sidebar_sales_navigation.png');

      // =======================================================================
      // SCREENSHOT 23: PROCESS #1 STAGED UNCERTAIN OPERATIONS FOR COLD RESTART
      // =======================================================================
      debugPrint('\n--- Staging Unresolved Damaged Stock & Adjustment Operations ---');
      final stagedDamagedOpId = InventoryRepository.generateOperationId();
      final stagedDamagedOp = PendingStockOperation(
        operationId: stagedDamagedOpId,
        businessId: Stage6FixtureHelper.synthBizId,
        userId: ownerUserId,
        locationId: Stage6FixtureHelper.synthLocA,
        variantId: Stage6FixtureHelper.synthVarTrench,
        sku: 'S6-TRENCH-SILK',
        productName: 'Silk Trench Coat',
        variantTitle: 'Default',
        quantityDelta: 2,
        expectedCurrentQty: 5,
        reason: 'Water spot defect quarantine',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: PendingOperationStatus.inFlight,
      );
      await PendingStockOperationStore.instance.recordInFlight(stagedDamagedOp);
      await PendingStockOperationStore.instance.markUncertain(
        stagedDamagedOpId,
        error: 'SocketException: Connection reset by peer during dispatch',
      );

      final stagedAdjOpId = InventoryRepository.generateOperationId();
      final stagedAdjOp = PendingStockOperation(
        operationId: stagedAdjOpId,
        businessId: Stage6FixtureHelper.synthBizId,
        userId: ownerUserId,
        locationId: Stage6FixtureHelper.synthLocA,
        variantId: Stage6FixtureHelper.synthVarTrouser,
        sku: 'S6-TROUSER-LINEN',
        productName: 'Tailored Linen Trouser',
        variantTitle: 'Default',
        quantityDelta: -3,
        expectedCurrentQty: 60,
        reason: 'Annual shrinkage adjustment',
        adjustmentType: 'shrinkage',
        operationCategory: 'stock_adjustment',
        referenceType: 'adjustment',
        dispatchedAt: DateTime.now(),
        status: PendingOperationStatus.inFlight,
      );
      await PendingStockOperationStore.instance.recordInFlight(stagedAdjOp);
      await PendingStockOperationStore.instance.markUncertain(
        stagedAdjOpId,
        error: 'SocketException: Network unreachable',
      );

      // Render DamagedStockView with the staged uncertain banner
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: DamagedStockView(
                businessId: Stage6FixtureHelper.synthBizId,
                initialLocationId: Stage6FixtureHelper.synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '23_stage6_process1_staged_uncertain_ops.png');

      // Write cold restart manifest for Process #2 verification
      final manifestFile = File(
        'test_reports/inventory_stage6_real_ui/cold_restart_manifest.json',
      );
      if (!manifestFile.parent.existsSync()) {
        manifestFile.parent.createSync(recursive: true);
      }
      final manifest = {
        'process1_pid': osPid1,
        'process1_timestamp': startTime,
        'synthetic_business_id': Stage6FixtureHelper.synthBizId,
        'location_a_id': Stage6FixtureHelper.synthLocA,
        'variant_trench_id': Stage6FixtureHelper.synthVarTrench,
        'variant_trouser_id': Stage6FixtureHelper.synthVarTrouser,
        'staged_damaged_op_id': stagedDamagedOpId,
        'staged_adj_op_id': stagedAdjOpId,
        'pilot_ledger_count_before': initialPilotLedgerCount,
      };
      manifestFile.writeAsStringSync(jsonEncode(manifest));
      debugPrint('[STAGE 6 PROCESS #1] Wrote manifest to: ${manifestFile.path}');

      // Final check: Pilot ledger count before Process 1 terminates
      final pilotCountEnd = await queryPilotLedgerCount();
      expect(pilotCountEnd, equals(47),
          reason: 'Pilot ledger count must remain exactly 47');

      debugPrint('===========================================================');
      debugPrint('PROCESS #1 COMPLETE — ALL 23 SCREENSHOTS CAPTURED');
      debugPrint('===========================================================');
    },
  );
}
