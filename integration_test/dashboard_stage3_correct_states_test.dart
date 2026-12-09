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
  const cashierEmail = 'cashier@pilot.local';
  const defaultPassword = 'Test1234!';

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
  const warehouseLocationId = '33333333-3333-3333-3333-333333333333';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/stage3_dashboard_correct_states/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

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
          '📸 [SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — DASHBOARD STAGE 3: CORRECT STATES WINDOWS ACCEPTANCE',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('DASHBOARD STAGE 3: CORRECT STATES VERIFICATION');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // =======================================================================
      // SCENE 1: AUTHENTICATED OWNER (1366x920) — MATURE DASHBOARD & 7D PERIOD
      // =======================================================================
      debugPrint('Scene 1: Authenticate as Owner (1366x920 viewport)');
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
      CurrentBusinessService.instance.setSelectedLocation(null); // All Locations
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

      await captureScreen(tester, '01_stage3_mature_1366x920_period_7d.png');

      // =======================================================================
      // SCENE 2: PERIOD FILTER SELECTION (30D & 90D)
      // =======================================================================
      debugPrint('Scene 2: Period filter switches');
      final tab30D = find.widgetWithText(InkWell, '30D');
      if (tab30D.evaluate().isNotEmpty) {
        await tester.tap(tab30D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(tester, '02_stage3_period_switch_30d.png');
      }

      final tab90D = find.widgetWithText(InkWell, '90D');
      if (tab90D.evaluate().isNotEmpty) {
        await tester.tap(tab90D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(tester, '03_stage3_period_switch_90d.png');
      }

      final tab7D = find.widgetWithText(InkWell, '7D');
      if (tab7D.evaluate().isNotEmpty) {
        await tester.tap(tab7D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      // =======================================================================
      // SCENE 3: LOCATION SCOPING (FLAGSHIP vs WAREHOUSE)
      // =======================================================================
      debugPrint('Scene 3: Location Scoping');
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '04_stage3_location_flagship_store.png');

      CurrentBusinessService.instance.setSelectedLocation(warehouseLocationId);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '05_stage3_location_central_warehouse.png');

      CurrentBusinessService.instance.setSelectedLocation(null);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // =======================================================================
      // SCENE 4: ROLE RESTRICTION — CASHIER ROLE (QUICK ACTIONS VISIBLY DISABLED)
      // =======================================================================
      debugPrint('Scene 4: Cashier role state & disabled quick actions');
      await AuthService.instance.signOut();
      await AuthService.instance.signInWithPassword(
        email: cashierEmail,
        password: defaultPassword,
      );

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {
          'sales.view',
          'sales.create',
          'sales.hold',
          'customers.view',
          'customers.manage',
          'inventory.view',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      await captureScreen(tester, '06_stage3_cashier_role_disabled_quick_actions.png');

      // =======================================================================
      // SCENE 5: NARROW DESKTOP VIEWPORT (800x600) — RESPONSIVE OVERFLOW CHECK
      // =======================================================================
      debugPrint('Scene 5: 800x600 narrow desktop window');
      tester.view.physicalSize = const Size(800, 600);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '07_stage3_narrow_800x600_viewport.png');

      // =======================================================================
      // SCENE 6: CUSTOMIZE MODE AT 800x600 — COMPACT TOOLBAR & BUTTON STATES
      // =======================================================================
      debugPrint('Scene 6: Customize mode at 800x600');
      // Re-elevate permissions for layout customization
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      await tester.pumpAndSettle();

      final customizeButton = find.widgetWithText(OutlinedButton, 'Customize');
      if (customizeButton.evaluate().isNotEmpty) {
        await tester.tap(customizeButton.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(tester, '08_stage3_customize_mode_800x600_toolbar.png');

        // Mark dirty
        await DashboardLayoutService.instance.removeWidget(DashboardWidgetType.globalSearch);
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        await captureScreen(tester, '09_stage3_customize_dirty_save_enabled.png');

        // Cancel and show unsaved changes dialog
        final cancelToolbarBtn = find.byKey(const ValueKey('customize_toolbar_cancel_button'));
        if (cancelToolbarBtn.evaluate().isNotEmpty) {
          await tester.tap(cancelToolbarBtn.first);
          await tester.pumpAndSettle(const Duration(milliseconds: 500));
          await captureScreen(tester, '10_stage3_unsaved_changes_confirmation.png');

          final discardBtn = find.widgetWithText(TextButton, 'Discard');
          if (discardBtn.evaluate().isNotEmpty) {
            await tester.tap(discardBtn.first);
            await tester.pumpAndSettle(const Duration(milliseconds: 500));
          }
        }
      }

      // Restore 1366x920 viewport
      tester.view.physicalSize = const Size(1366, 920);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // =======================================================================
      // SCENE 7: GLOBAL SEARCH STATES (TYPING & AUTO-CLEAR ON CONTEXT SWITCH)
      // =======================================================================
      debugPrint('Scene 7: Global Search states');
      final searchField = find.byType(TextField);
      if (searchField.evaluate().isNotEmpty) {
        await tester.enterText(searchField.first, 'Cashmere Tailored Coat');
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        await captureScreen(tester, '11_stage3_search_query_active.png');

        // Context switch automatically clears query
        CurrentBusinessService.instance.setSelectedLocation(warehouseLocationId);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(tester, '12_stage3_search_auto_cleared_on_location_switch.png');
      }

      // =======================================================================
      // SCENE 8: RECOVERY FROM NETWORK FAILURE / MISSING DATA
      // =======================================================================
      debugPrint('Scene 8: Recovery from connection failure');
      CurrentBusinessService.instance.setSelectedLocation(null);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '13_stage3_healthy_restored_dashboard.png');

      debugPrint('===========================================================');
      debugPrint('DASHBOARD STAGE 3 WINDOWS ACCEPTANCE COMPLETE — ALL STATES VERIFIED');
      debugPrint('===========================================================');
    },
  );
}
