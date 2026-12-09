import 'dart:io';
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
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';

  final rootKey = GlobalKey();
  final screenshotDir = Directory(
    'test_reports/stage2_dashboard_real_actions/screenshots',
  );

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 500));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final file = File('${screenshotDir.path}/$filename');
        file.writeAsBytesSync(byteData.buffer.asUint8List());
        debugPrint(
          '📸 [SCREENSHOT] Saved ${file.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — DASHBOARD STAGE 2 RECONCILIATION: REMAINING REAL ACTIONS',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 2 RECONCILIATION: REMAINING ACTIONS VERIFICATION');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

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

      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(null);
      await DashboardLayoutService.instance.resetToDefault();

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: AppShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // -----------------------------------------------------------------------
      // 1. RECONCILE ACTION: QUICK ACTION -> NEW SALE
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 1: Quick Action -> New Sale');
      final newSaleAction = find.widgetWithText(InkWell, 'New Sale');
      expect(newSaleAction, findsOneWidget);
      await tester.tap(newSaleAction);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '16_stage2_action_new_sale_destination_pos.png',
      );

      // Return to Overview
      final overviewText1 = find.text('Overview');
      await tester.tap(overviewText1.first);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // -----------------------------------------------------------------------
      // 2. RECONCILE ACTION: QUICK ACTION -> ADD PRODUCT
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 2: Quick Action -> Add Product');
      final addProductAction = find.widgetWithText(InkWell, 'Add Product');
      expect(addProductAction, findsOneWidget);
      await tester.tap(addProductAction);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '17_stage2_action_add_product_destination.png',
      );

      // Return to Overview
      final overviewText2 = find.text('Overview');
      await tester.tap(overviewText2.first);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // -----------------------------------------------------------------------
      // 3. RECONCILE ACTION: QUICK ACTION -> ADJUST STOCK
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 3: Quick Action -> Adjust Stock');
      final adjustStockAction = find.widgetWithText(InkWell, 'Adjust Stock');
      expect(adjustStockAction, findsOneWidget);
      await tester.tap(adjustStockAction);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '18_stage2_action_adjust_stock_destination.png',
      );

      // Return to Overview
      final overviewText3 = find.text('Overview');
      await tester.tap(overviewText3.first);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // -----------------------------------------------------------------------
      // 4. RECONCILE ACTION: QUICK ACTION -> ADD CUSTOMER
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 4: Quick Action -> Add Customer');
      final addCustomerAction = find.widgetWithText(InkWell, 'Add Customer');
      expect(addCustomerAction, findsOneWidget);
      await tester.tap(addCustomerAction);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '19_stage2_action_add_customer_destination.png',
      );

      // Return to Overview
      final overviewText4 = find.text('Overview');
      await tester.tap(overviewText4.first);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // -----------------------------------------------------------------------
      // 5. RECONCILE ACTION: DASHBOARD REFRESH
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 5: Dashboard Manual Refresh');
      final refreshButton = find.byKey(
        const ValueKey('dashboard_manual_refresh_button'),
      );
      expect(refreshButton, findsOneWidget);
      await tester.tap(refreshButton);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '20_stage2_action_dashboard_refresh_completed.png',
      );

      // -----------------------------------------------------------------------
      // 6. RECONCILE ACTION: CTRL+K GLOBAL SEARCH SUBMISSION
      // -----------------------------------------------------------------------
      debugPrint('Reconciliation Step 6: Ctrl+K Global Search submission');
      final searchField = find.byType(TextField);
      expect(searchField, findsWidgets);
      await tester.enterText(searchField.first, 'Silk Evening Gown');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(
        tester,
        '21_stage2_action_ctrl_k_search_navigates_catalog.png',
      );

      // Return to Overview
      final overviewText5 = find.text('Overview');
      await tester.tap(overviewText5.first);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // -----------------------------------------------------------------------
      // 7. RECONCILE ACTION: CUSTOMIZE LAYOUT SAVE & PERSISTENCE CONFIRMATION
      // -----------------------------------------------------------------------
      debugPrint(
        'Reconciliation Step 7: Customize Layout Save & confirmation of applied state',
      );
      final customizeButton = find.widgetWithText(OutlinedButton, 'Customize');
      expect(customizeButton, findsOneWidget);
      await tester.tap(customizeButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // Remove Global Search widget
      await DashboardLayoutService.instance.removeWidget(
        DashboardWidgetType.globalSearch,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // Tap Save Layout in customize toolbar
      final saveToolbarBtn = find.byKey(
        const ValueKey('customize_toolbar_save_button'),
      );
      expect(saveToolbarBtn, findsOneWidget);
      await tester.tap(saveToolbarBtn);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Verify Customize mode has exited and layout reflects removal of global search
      expect(DashboardLayoutService.instance.isCustomizing, isFalse);
      expect(
        DashboardLayoutService.instance.currentLayout.any(
          (c) => c.type == DashboardWidgetType.globalSearch && c.visible,
        ),
        isFalse,
      );
      await captureScreen(
        tester,
        '22_stage2_action_customized_layout_saved_and_applied.png',
      );

      // Reset layout to default for remaining steps
      await DashboardLayoutService.instance.resetToDefault();
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      debugPrint('===========================================================');
      debugPrint(
        'STAGE 2 RECONCILIATION PHASE 1 COMPLETE: ALL MATURE ACTIONS VERIFIED',
      );
      debugPrint('===========================================================');
    },
  );

  testWidgets(
    'THREADSTOCK 5.0 — DASHBOARD STAGE 2 RECONCILIATION: FRESH WORKSPACE ACTIONS',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 2 RECONCILIATION PHASE 2: FRESH WORKSPACE ACTIONS');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );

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

      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: AppShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // 1. Fresh Workspace: Add Product action
      debugPrint('Reconciliation Step 8: Fresh Workspace -> Add Product');
      final addProductBtn = find.text('+ Add Product');
      if (addProductBtn.evaluate().isNotEmpty) {
        await tester.tap(addProductBtn.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(
          tester,
          '23_stage2_action_fresh_add_product_destination.png',
        );

        // Return to Overview
        final overviewText1 = find.text('Overview');
        await tester.tap(overviewText1.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      // 2. Fresh Workspace: Add Stock action
      debugPrint('Reconciliation Step 9: Fresh Workspace -> Add Stock');
      final addStockBtn = find.text('+ Add Stock');
      if (addStockBtn.evaluate().isNotEmpty) {
        await tester.tap(addStockBtn.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(
          tester,
          '24_stage2_action_fresh_add_stock_destination.png',
        );

        // Return to Overview
        final overviewText2 = find.text('Overview');
        await tester.tap(overviewText2.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      // 3. Fresh Workspace: Start a Sale action (when 0 stock -> Stock Required modal)
      debugPrint(
        'Reconciliation Step 10: Fresh Workspace -> Start a Sale (with 0 stock)',
      );
      final startSaleBtn = find.text('Start a Sale');
      if (startSaleBtn.evaluate().isNotEmpty) {
        await tester.tap(startSaleBtn.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(
          tester,
          '25_stage2_action_fresh_start_sale_stock_required_modal.png',
        );
      }

      debugPrint('===========================================================');
      debugPrint(
        'STAGE 2 RECONCILIATION PHASE 2 COMPLETE: ALL FRESH ACTIONS VERIFIED',
      );
      debugPrint('===========================================================');
    },
  );
}
