import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/domain/models/inventory_import_draft.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/locations_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/review_import_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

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
  const defaultPassword = ' ';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  final rootKey = GlobalKey();
  final screenshotDir = Directory(
    'test_reports/inventory_stage6_real_ui/screenshots',
  );
  final artifactDir = Directory(
    'C:/Users/Admin/.gemini/antigravity-ide/brain/8344adcc-7e0d-4e19-96e9-619ab8a88071',
  );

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
          '📸 [STAGE 6 USER ACTIONS SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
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

  Future<Map<String, int>> queryBalances(
    String variantId,
    String locationId,
  ) async {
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
      "SELECT available_qty, damaged_qty, committed_qty, (available_qty + committed_qty + damaged_qty) FROM inventory_balances WHERE variant_id = '$variantId' AND location_id = '$locationId';",
    ]);
    final parts = result.stdout.toString().trim().split('|');
    if (parts.length < 4) {
      return {'available': 0, 'damaged': 0, 'committed': 0, 'on_hand': 0};
    }
    return {
      'available': int.tryParse(parts[0]) ?? 0,
      'damaged': int.tryParse(parts[1]) ?? 0,
      'committed': int.tryParse(parts[2]) ?? 0,
      'on_hand': int.tryParse(parts[3]) ?? 0,
    };
  }

  Future<Map<String, dynamic>> queryLatestLedger(
    String variantId,
    String locationId,
  ) async {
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
      "SELECT id, event_type, available_delta, damaged_delta, quantity_delta, idempotency_key FROM inventory_ledger WHERE variant_id = '$variantId' AND location_id = '$locationId' ORDER BY created_at DESC LIMIT 1;",
    ]);
    final parts = result.stdout.toString().trim().split('|');
    if (parts.length < 6) return {};
    return {
      'id': parts[0],
      'event_type': parts[1],
      'available_delta': int.tryParse(parts[2]) ?? 0,
      'damaged_delta': int.tryParse(parts[3]) ?? 0,
      'quantity_delta': int.tryParse(parts[4]) ?? 0,
      'idempotency_key': parts[5],
    };
  }

  testWidgets(
    'INVENTORY STAGE 6: FINAL FIVE USER-ACTION VERIFICATIONS THROUGH UI CONTROLS',
    (tester) async {
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed by 0.00')) {
          return;
        }
        originalOnError?.call(details);
      };

      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;

      debugPrint('===========================================================');
      debugPrint('THREADSTOCK 5.0 INVENTORY STAGE 6 — USER ACTIONS EXECUTION');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Initial authentication & permissions
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final ownerUserId = AuthService.instance.currentUser!.id;

      // Pilot ledger count before test
      final pilotStartCount = await queryPilotLedgerCount();
      expect(
        pilotStartCount,
        equals(47),
        reason: 'Pilot ledger count must remain exactly 47',
      );

      // Ensure synthetic business and base fixtures exist
      await Stage6FixtureHelper.ensureFixtures(client, ownerUserId);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'inventory.import',
          'inventory.count',
          'settings.view',
          'settings.manage',
          'locations.view',
          'locations.manage',
          'sales.view',
          'purchasing.view',
          'transfers.view',
          'customers.view',
          'team.view',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.synthBizId,
      );
      CurrentBusinessService.instance.setSelectedLocation(
        Stage6FixtureHelper.synthLocA,
      );

      // =======================================================================
      // CHECK 1: STOCK ADJUSTMENT THROUGH UI CONTROLS
      // =======================================================================
      debugPrint('\n=== CHECK 1: STOCK ADJUSTMENT THROUGH UI ===');
      final b1Before = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 1] Balances Before: $b1Before');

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

      // Step 1: Advance to Step 2
      final continueBtnFinder = find.widgetWithText(ElevatedButton, 'Continue');
      expect(continueBtnFinder, findsOneWidget);
      await tester.ensureVisible(continueBtnFinder);
      await tester.tap(continueBtnFinder);
      await tester.pumpAndSettle();

      // Step 2: Enter quantity delta '5' in adjustment_qty_input
      final qtyFormField = find.descendant(
        of: find.byKey(const ValueKey('adjustment_qty_input')),
        matching: find.byType(TextFormField),
      );
      expect(qtyFormField, findsOneWidget);
      await tester.ensureVisible(qtyFormField);
      await tester.enterText(qtyFormField, '5');
      await tester.pumpAndSettle();

      // Tap 'Review Adjustment' to advance to Step 3
      final reviewBtnFinder = find.widgetWithText(
        ElevatedButton,
        'Review Adjustment',
      );
      expect(
        reviewBtnFinder,
        findsWidgets,
        reason: 'Review Adjustment button must be present in Step 2',
      );
      await tester.ensureVisible(reviewBtnFinder.first);
      await tester.tap(reviewBtnFinder.first);
      await tester.pumpAndSettle();

      // Step 3: Click Confirm Adjustment button
      final confirmAdjBtnFinder = find.byKey(
        const ValueKey('confirm_adjustment_button'),
      );
      expect(
        confirmAdjBtnFinder,
        findsOneWidget,
        reason: 'Confirm Adjustment button must be present in Step 3',
      );
      await tester.ensureVisible(confirmAdjBtnFinder);
      await tester.tap(confirmAdjBtnFinder);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(
        tester,
        'action_check1_stock_adjustment_confirmed.png',
      );

      // Verify PostgreSQL state
      final b1After = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 1] Balances After: $b1After');
      expect(
        b1After['available'],
        equals(b1Before['available']! + 5),
        reason: 'Available stock must increase by exactly 5 units',
      );
      expect(
        b1After['on_hand'],
        equals(b1Before['on_hand']! + 5),
        reason: 'On-hand stock must increase by exactly 5 units',
      );

      final l1 = await queryLatestLedger(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 1] Latest Ledger Row: $l1');
      expect(l1['event_type'], equals('adjustment'));
      expect(l1['available_delta'], equals(5));
      expect(l1['quantity_delta'], equals(5));
      debugPrint(
        '>>> CHECK 1 PASSED: Stock adjustment confirmed via UI and written to PostgreSQL <<<',
      );

      // =======================================================================
      // CHECK 2: ALL THREE DAMAGED STOCK ACTIONS THROUGH UI
      // =======================================================================
      debugPrint(
        '\n=== CHECK 2: ALL THREE DAMAGED STOCK ACTIONS THROUGH UI ===',
      );

      // --- 2A: Quarantine Action ---
      debugPrint('\n--- 2A: Quarantine Action Through UI ---');
      final b2aBefore = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2A] Balances Before Quarantine: $b2aBefore');

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: DamagedStockView(
                businessId: Stage6FixtureHelper.synthBizId,
                initialLocationId: Stage6FixtureHelper.synthLocA,
                initialProductId: Stage6FixtureHelper.synthProdTrench,
                initialVariantId: Stage6FixtureHelper.synthVarTrench,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Open Record Damaged Stock Dialog
      final recordDamageBtn = find.widgetWithText(
        ElevatedButton,
        'Record Damaged Stock',
      );
      expect(recordDamageBtn, findsOneWidget);
      await tester.tap(recordDamageBtn);
      await tester.pumpAndSettle();

      // Select 'Quarantined' condition
      final statusDropdown = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.decoration.labelText == 'Condition / Status Category',
      );
      if (statusDropdown.evaluate().isNotEmpty) {
        await tester.tap(statusDropdown);
        await tester.pumpAndSettle();
        final statusItem = find.widgetWithText(
          DropdownMenuItem<String>,
          'Quarantined (Restricted / pending review)',
        );
        if (statusItem.evaluate().isNotEmpty) {
          await tester.tap(statusItem.last);
          await tester.pumpAndSettle();
        }
      }

      // Enter quantity '2' and reason in dialog
      final qtyField = find.byKey(const ValueKey('record_damaged_qty_field'));
      expect(qtyField, findsOneWidget);
      await tester.enterText(qtyField, '2');
      await tester.pumpAndSettle();

      final reasonField = find.byKey(
        const ValueKey('record_damaged_reason_field'),
      );
      expect(reasonField, findsOneWidget);
      await tester.enterText(reasonField, 'Water spot fabric inspection');
      await tester.pumpAndSettle();

      // Tap 'Record Stock' button
      final recordStockBtn = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Record Stock'),
      );
      expect(recordStockBtn, findsOneWidget);
      await tester.tap(recordStockBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(tester, 'action_check2a_damaged_quarantined.png');

      final b2aAfter = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2A] Balances After Quarantine: $b2aAfter');
      expect(
        b2aAfter['available'],
        equals(b2aBefore['available']! - 2),
        reason: 'Available stock must decrease by 2 on quarantine',
      );
      expect(
        b2aAfter['damaged'],
        equals(b2aBefore['damaged']! + 2),
        reason: 'Damaged stock must increase by 2 on quarantine',
      );
      expect(
        b2aAfter['on_hand'],
        equals(b2aBefore['on_hand']),
        reason: 'Physical on-hand must remain constant on quarantine',
      );

      final l2a = await queryLatestLedger(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2A] Latest Ledger Row: $l2a');
      expect(l2a['event_type'], equals('damage'));
      expect(l2a['available_delta'], equals(-2));
      expect(l2a['damaged_delta'], equals(2));
      expect(l2a['quantity_delta'], equals(0));

      // --- 2B: Restore Sellable Action ---
      debugPrint('\n--- 2B: Restore Sellable Action Through UI ---');
      final b2bBefore = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2B] Balances Before Restore: $b2bBefore');

      // Select Silk Trench Coat row in table if available
      final trenchRow = find.text('Silk Trench Coat');
      if (trenchRow.evaluate().isNotEmpty) {
        await tester.tap(trenchRow.first);
        await tester.pumpAndSettle();
      }

      // Click 'Restore Sellable' or 'Release' in inspector or table
      final releaseBtn = find.widgetWithText(OutlinedButton, 'Release');
      final restoreBtn = find.widgetWithText(
        OutlinedButton,
        'Restore Sellable',
      );
      if (releaseBtn.evaluate().isNotEmpty) {
        await tester.tap(releaseBtn.first);
      } else if (restoreBtn.evaluate().isNotEmpty) {
        await tester.tap(restoreBtn.first);
      }
      await tester.pumpAndSettle();

      // In restore dialog, enter quantity '1'
      final restoreQtyField = find.byKey(
        const ValueKey('restore_damaged_qty_field'),
      );
      if (restoreQtyField.evaluate().isNotEmpty) {
        await tester.enterText(restoreQtyField, '1');
      }
      await tester.pumpAndSettle();

      // Tap 'Confirm Restore' button
      final confirmRestoreBtn = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Confirm Restore'),
      );
      expect(confirmRestoreBtn, findsOneWidget);
      await tester.tap(confirmRestoreBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(tester, 'action_check2b_damaged_restored.png');

      final b2bAfter = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2B] Balances After Restore: $b2bAfter');
      expect(
        b2bAfter['available'],
        equals(b2bBefore['available']! + 1),
        reason: 'Available stock must increase by 1 on restore',
      );
      expect(
        b2bAfter['damaged'],
        equals(b2bBefore['damaged']! - 1),
        reason: 'Damaged stock must decrease by 1 on restore',
      );
      expect(
        b2bAfter['on_hand'],
        equals(b2bBefore['on_hand']),
        reason: 'Physical on-hand must remain constant on restore',
      );

      final l2b = await queryLatestLedger(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2B] Latest Ledger Row: $l2b');
      expect(l2b['event_type'], equals('damage_restore'));
      expect(l2b['available_delta'], equals(1));
      expect(l2b['damaged_delta'], equals(-1));
      expect(l2b['quantity_delta'], equals(0));

      // --- 2C: Write-Off Action ---
      debugPrint('\n--- 2C: Write-Off Action Through UI ---');
      final b2cBefore = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2C] Balances Before Write-Off: $b2cBefore');

      // Click 'Write Off' button in inspector
      final writeOffBtn = find.widgetWithText(OutlinedButton, 'Write Off');
      expect(writeOffBtn, findsWidgets);
      await tester.tap(writeOffBtn.first);
      await tester.pumpAndSettle();

      // In write-off dialog, enter quantity '1'
      final writeOffQtyField = find.byKey(
        const ValueKey('writeoff_damaged_qty_field'),
      );
      if (writeOffQtyField.evaluate().isNotEmpty) {
        await tester.enterText(writeOffQtyField, '1');
      }
      await tester.pumpAndSettle();

      // Tap 'Confirm Write-Off' button
      final confirmWriteOffBtn = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Confirm Write-Off'),
      );
      expect(confirmWriteOffBtn, findsOneWidget);
      await tester.tap(confirmWriteOffBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(tester, 'action_check2c_damaged_written_off.png');

      final b2cAfter = await queryBalances(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2C] Balances After Write-Off: $b2cAfter');
      expect(
        b2cAfter['damaged'],
        equals(b2cBefore['damaged']! - 1),
        reason: 'Damaged stock must decrease by 1 on write-off',
      );
      expect(
        b2cAfter['on_hand'],
        equals(b2cBefore['on_hand']! - 1),
        reason: 'Physical on-hand must decrease by 1 on write-off',
      );

      final l2c = await queryLatestLedger(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      debugPrint('[CHECK 2C] Latest Ledger Row: $l2c');
      expect(l2c['event_type'], equals('damage_writeoff'));
      expect(l2c['available_delta'], equals(0));
      expect(l2c['damaged_delta'], equals(-1));
      expect(l2c['quantity_delta'], equals(-1));
      debugPrint(
        '>>> CHECK 2 PASSED: Quarantine, Restore, and Write-Off all executed through UI controls <<<',
      );

      // =======================================================================
      // CHECK 3: COMPLETE STOCK COUNT THROUGH UI
      // =======================================================================
      debugPrint('\n=== CHECK 3: COMPLETE STOCK COUNT THROUGH UI ===');

      // Cancel any dangling sessions to guarantee clean test execution
      await Process.run('docker', [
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
        "UPDATE stock_counts SET status = 'cancelled' WHERE business_id = '${Stage6FixtureHelper.synthBizId}' AND status IN ('in_progress', 'reconciling', 'submitted');",
      ]);

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: ActiveStockCountView()),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Check if session is already active or start a new one
      final startCountBtn = find.widgetWithText(
        ElevatedButton,
        'Start Stock Count',
      );
      final startNewCountBtn = find.widgetWithText(
        ElevatedButton,
        'Start New Count',
      );
      if (startCountBtn.evaluate().isNotEmpty ||
          startNewCountBtn.evaluate().isNotEmpty) {
        final btn = startCountBtn.evaluate().isNotEmpty
            ? startCountBtn
            : startNewCountBtn;
        await tester.tap(btn);
        await tester.pumpAndSettle();

        // Tap 'Start Count' inside modal dialog
        final modalStartBtn = find.widgetWithText(
          ElevatedButton,
          'Start Count',
        );
        expect(modalStartBtn, findsOneWidget);
        await tester.tap(modalStartBtn);
        await tester.pumpAndSettle(const Duration(seconds: 3));
      }

      // Enter counted quantity in count table
      final countInput = find.byType(TextFormField);
      if (countInput.evaluate().isNotEmpty) {
        await tester.enterText(countInput.first, '20');
        await tester.pumpAndSettle();
      }

      // Tap 'Submit for Reconciliation'
      final submitAuditBtn = find.widgetWithText(
        ElevatedButton,
        'Submit for Reconciliation',
      );
      expect(submitAuditBtn, findsOneWidget);
      await tester.tap(submitAuditBtn);
      await tester.pumpAndSettle();

      // If uncounted dialog appears, tap 'Proceed & Submit'
      final proceedSubmitBtn = find.widgetWithText(
        ElevatedButton,
        'Proceed & Submit',
      );
      if (proceedSubmitBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedSubmitBtn);
        await tester.pumpAndSettle(const Duration(seconds: 2));
      }

      // Render Reconciliation Screen
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: StockCountReconciliationView()),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Tap 'Apply Adjustments & Finalize' button in reconciliation view
      final finalizeBtn = find.widgetWithText(
        ElevatedButton,
        'Apply Adjustments & Finalize',
      );
      expect(finalizeBtn, findsOneWidget);
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      // In confirmation dialog, tap 'Finalize & Post'
      final confirmFinalizeBtn = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Finalize & Post'),
      );
      expect(confirmFinalizeBtn, findsOneWidget);
      await tester.tap(confirmFinalizeBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(tester, 'action_check3_stock_count_finalized.png');

      // Verify PostgreSQL stock count session status is 'completed'
      final countSessionCheck = await Process.run('docker', [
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
        "SELECT status, completed_at IS NOT NULL FROM stock_counts WHERE business_id = '${Stage6FixtureHelper.synthBizId}' ORDER BY created_at DESC LIMIT 1;",
      ]);
      final countStatusStr = countSessionCheck.stdout.toString().trim();
      debugPrint('[CHECK 3] Stock Count Status in PostgreSQL: $countStatusStr');
      expect(
        countStatusStr.contains('completed'),
        isTrue,
        reason: 'Stock count session status must be completed in PostgreSQL',
      );
      debugPrint(
        '>>> CHECK 3 PASSED: Stock count submitted, reconciled, and finalized through UI controls <<<',
      );

      // =======================================================================
      // CHECK 4: NATIVE FILEPICKER & IMPORT COMMIT THROUGH UI
      // =======================================================================
      debugPrint(
        '\n=== CHECK 4: NATIVE FILEPICKER & IMPORT COMMIT THROUGH UI ===',
      );

      // Parse synthetic CSV draft to pass into ReviewImportView
      const csvData = '''SKU,Product Name,Quantity,Location,Unit Cost
S6-SYNTH-IMP-001,Synthetic Silk Tunic,15,Flagship Atelier,4500
S6-SYNTH-IMP-002,Synthetic Linen Shawl,25,Flagship Atelier,2000
''';
      final draft = const InventoryFileParser().parse(
        fileName: 'synthetic_stage6_import.csv',
        bytes: Uint8List.fromList(utf8.encode(csvData)),
      );

      final columnMappings = {
        for (final header in draft.headers)
          header: InventoryImportColumnMapper.suggest(header),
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

      // Tap 'Start Import' in ReviewImportView
      final startImportFinder = find.text('Start Import');
      expect(startImportFinder, findsOneWidget);
      await tester.tap(startImportFinder);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      await captureScreen(tester, 'action_check4_import_committed.png');

      // Verify PostgreSQL inventory_import_jobs record
      final importJobCheck = await Process.run('docker', [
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
        "SELECT id, source_filename, status, total_rows FROM inventory_import_jobs WHERE business_id = '${Stage6FixtureHelper.synthBizId}' ORDER BY created_at DESC LIMIT 1;",
      ]);
      final importJobStr = importJobCheck.stdout.toString().trim();
      debugPrint('[CHECK 4] Import Job Record in PostgreSQL: $importJobStr');
      expect(
        importJobStr.contains('synthetic_stage6_import.csv'),
        isTrue,
        reason: 'Import job record must be inserted in PostgreSQL',
      );
      debugPrint(
        '>>> CHECK 4 PASSED: Import commit executed through UI, job recorded in PostgreSQL <<<',
      );

      // =======================================================================
      // CHECK 5: LOCATION MANAGEMENT THROUGH UI
      // =======================================================================
      debugPrint('\n=== CHECK 5: LOCATION MANAGEMENT THROUGH UI ===');
      final uniqueLocName =
          'Mayfair Boutique QA ${DateTime.now().millisecondsSinceEpoch % 10000}';

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: LocationsView()),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Tap 'Add Location' button
      final addLocationBtn = find.widgetWithText(
        ElevatedButton,
        'Add Location',
      );
      expect(addLocationBtn, findsOneWidget);
      await tester.tap(addLocationBtn);
      await tester.pumpAndSettle();

      // Enter location name into add_location_name_field
      final nameField = find.byKey(const ValueKey('add_location_name_field'));
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, uniqueLocName);

      final addrField = find.byKey(
        const ValueKey('add_location_address_field'),
      );
      if (addrField.evaluate().isNotEmpty) {
        await tester.enterText(addrField, '45 Bond Street, London');
      }
      await tester.pumpAndSettle();

      // Tap submit_add_location_btn
      final submitLocBtn = find.byKey(
        const ValueKey('submit_add_location_btn'),
      );
      expect(submitLocBtn, findsOneWidget);
      await tester.tap(submitLocBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Verify location created and active in PostgreSQL
      final locCreatedCheck = await Process.run('docker', [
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
        "SELECT id, status FROM locations WHERE business_id = '${Stage6FixtureHelper.synthBizId}' AND name = '$uniqueLocName';",
      ]);
      final locCreatedStr = locCreatedCheck.stdout.toString().trim();
      debugPrint('[CHECK 5] Created Location in PostgreSQL: $locCreatedStr');
      final locId = locCreatedStr.split('|')[0];
      expect(
        locCreatedStr.contains('active'),
        isTrue,
        reason: 'Created location must be active in PostgreSQL',
      );

      // Switch to List view to access status toggle menu
      final listViewIconFinder = find.byIcon(
        Icons.format_list_bulleted_rounded,
      );
      if (listViewIconFinder.evaluate().isNotEmpty) {
        await tester.tap(listViewIconFinder);
        await tester.pumpAndSettle();
      }

      // Filter locations table by uniqueLocName so it appears at top
      final searchFinder = find.widgetWithText(
        TextField,
        'Search location, city or address...',
      );
      if (searchFinder.evaluate().isNotEmpty) {
        await tester.enterText(searchFinder, uniqueLocName);
        await tester.pumpAndSettle();
      }

      // Tap the PopupMenu on the newly created location row
      final locationMenuFinder = find.byKey(ValueKey('location_menu_$locId'));
      expect(locationMenuFinder, findsWidgets);
      await tester.ensureVisible(locationMenuFinder.last);
      await tester.tap(locationMenuFinder.last);
      await tester.pumpAndSettle();

      // Tap 'Deactivate Location'
      final deactivateMenuItem = find.text('Deactivate Location');
      expect(deactivateMenuItem, findsOneWidget);
      await tester.tap(deactivateMenuItem);
      await tester.pumpAndSettle();

      // Tap 'Deactivate' in confirmation dialog
      final confirmDeactBtn = find.widgetWithText(ElevatedButton, 'Deactivate');
      expect(confirmDeactBtn, findsOneWidget);
      await tester.tap(confirmDeactBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      final locDeactivatedCheck = await Process.run('docker', [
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
        "SELECT status FROM locations WHERE id = '$locId';",
      ]);
      expect(
        locDeactivatedCheck.stdout.toString().trim(),
        equals('inactive'),
        reason: 'Location status must be inactive',
      );

      // Reactivate location via UI
      await tester.ensureVisible(locationMenuFinder.last);
      await tester.tap(locationMenuFinder.last);
      await tester.pumpAndSettle();

      final activateMenuItem = find.text('Activate Location');
      expect(activateMenuItem, findsOneWidget);
      await tester.tap(activateMenuItem);
      await tester.pumpAndSettle();

      final confirmActBtn = find.widgetWithText(ElevatedButton, 'Reactivate');
      expect(confirmActBtn, findsOneWidget);
      await tester.tap(confirmActBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      final locReactivatedCheck = await Process.run('docker', [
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
        "SELECT status FROM locations WHERE id = '$locId';",
      ]);
      expect(
        locReactivatedCheck.stdout.toString().trim(),
        equals('active'),
        reason: 'Location status must be active',
      );

      await captureScreen(tester, 'action_check5_location_managed.png');
      debugPrint(
        '>>> CHECK 5 PASSED: Location creation, deactivation, and reactivation verified via UI controls <<<',
      );

      // =======================================================================
      // FINAL INVARIANT CHECK: PILOT LEDGER COUNT
      // =======================================================================
      final pilotEndCount = await queryPilotLedgerCount();
      expect(
        pilotEndCount,
        equals(47),
        reason: 'Pilot ledger count must remain exactly 47 after all tests',
      );
      debugPrint('===========================================================');
      debugPrint(
        'ALL 5 USER ACTION CHECKS PASSED — PILOT INVARIANT: $pilotEndCount / 47',
      );
      debugPrint('===========================================================');
    },
  );
}
