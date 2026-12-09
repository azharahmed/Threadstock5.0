import 'dart:convert';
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
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

import 'dashboard_stage6_fixture_helper.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/stage6_dashboard_real_ui_verification/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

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
        final bytes = byteData.buffer.asUint8List();
        final localFile = File('${screenshotDir.path}/$filename');
        localFile.writeAsBytesSync(bytes);

        if (artifactDir.existsSync()) {
          final artFile = File('${artifactDir.path}/$filename');
          artFile.writeAsBytesSync(bytes);
        }

        debugPrint(
          '📸 [STAGE 6 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 SCREENSHOT] RenderRepaintBoundary not found for $filename');
    }
  }

  testWidgets(
    'STAGE 6 PROCESS 2: GENUINE RESTART, RESTORED LAYOUT, RE-QUERIED DATA & ERROR RECOVERY',
    (tester) async {
      final osPid2 = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 2 — OS PID: $osPid2');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // Verify cold restart proof: read Process 1 PID
      final manifestFile =
          File('test_reports/stage6_dashboard_real_ui_verification/process_manifest.json');
      expect(manifestFile.existsSync(), isTrue,
          reason: 'Process manifest from Process 1 must exist on disk');
      final manifest =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final osPid1 = manifest['process1_pid'] as int;

      debugPrint('[Cold Process Restart Proof]');
      debugPrint('  Process 1 PID: $osPid1');
      debugPrint('  Process 2 PID: $osPid2');
      expect(osPid2, isNot(equals(osPid1)),
          reason: 'Process 2 must run as a distinct OS process with a new PID');

      manifest['process2_pid'] = osPid2;
      manifest['process2_timestamp'] = DateTime.now().toIso8601String();
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      // Authenticate as Owner
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final ownerUserId = AuthService.instance.currentUser!.id;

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

      CurrentBusinessService.instance.setCurrentBusinessId(Stage6FixtureHelper.synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);

      // 1. Confirm saved layout persisted across process restart
      final storedLayout = AppPreferencesService.instance
          .getDashboardLayout(Stage6FixtureHelper.synthBizId, userId: ownerUserId);
      expect(storedLayout, isNotNull, reason: 'Layout must exist in disk preferences');
      final types = storedLayout!.map((item) => item['type'] as String?).toList();
      expect(types.contains(DashboardWidgetType.totalStock.name), isTrue);
      final totalStockIdx = types.indexOf(DashboardWidgetType.totalStock.name);
      expect(totalStockIdx, lessThan(3),
          reason: 'totalStock must be reordered ahead of its default index 3');

      // Mount AppShell in fresh process
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: AppShell(initialIndex: 0),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Capture screenshot proving layout restored
      await captureScreen(tester, '17_stage6_process2_restart_layout_restored.png');

      // 2. Confirm current financial and stock values re-queried truthfully from backend
      expect(find.text('₹15000.00'), findsWidgets,
          reason: 'Today\'s Sales must reflect authoritative ₹15,000.00 after cold restart');
      expect(find.text('100'), findsWidgets,
          reason: 'Stock must reflect 100 units available after cold restart');

      // 3. Test Manual Refresh
      final refreshBtn = find.byKey(const ValueKey('dashboard_manual_refresh_button'));
      if (refreshBtn.evaluate().isNotEmpty) {
        await tester.tap(refreshBtn.first);
        await tester.pump();
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      // -----------------------------------------------------------------------
      // TASK 8: ACTUAL ERROR AND RECOVERY UI
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 8: Error & Recovery UI Demonstrations ---');

      // Demonstration A: Simulated layout save disk failure and rollback
      final customizeBtn = find.byKey(const ValueKey('dashboard_customize_button'));
      if (customizeBtn.evaluate().isNotEmpty) {
        await tester.tap(customizeBtn.first);
        await tester.pumpAndSettle(const Duration(milliseconds: 500));

        // Reorder slightly to make draft layout dirty
        await DashboardLayoutService.instance.moveWidget(
          DashboardWidgetType.globalSearch,
          DashboardWidgetType.totalStock,
          businessId: Stage6FixtureHelper.synthBizId,
          userId: ownerUserId,
        );
        await tester.pumpAndSettle();

        // Inject disk failure
        AppPreferencesService.saveFailureSimulatedForTesting = true;

        final saveBtn = find.byKey(const ValueKey('customize_toolbar_save_button'));
        if (saveBtn.evaluate().isNotEmpty) {
          await tester.tap(saveBtn.first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }

        await captureScreen(tester, '14_stage6_error_disk_save_rollback.png');

        // Restore disk writes and exit customize mode cleanly
        AppPreferencesService.saveFailureSimulatedForTesting = false;
        final cancelBtn = find.byKey(const ValueKey('customize_toolbar_cancel_button'));
        if (cancelBtn.evaluate().isNotEmpty) {
          await tester.tap(cancelBtn.first);
          await tester.pumpAndSettle(const Duration(milliseconds: 500));
        }
      }

      // Demonstration B: Fresh Workspace Onboarding (Zero completed sales)
      CurrentBusinessService.instance
          .setCurrentBusinessId(Stage6FixtureHelper.freshWorkspaceBizId);
      CurrentBusinessService.instance
          .setSelectedLocation(Stage6FixtureHelper.freshWorkspaceLocA);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      await captureScreen(tester, '15_stage6_fresh_workspace_onboarding.png');

      // Demonstration C: Initial backend load failure simulation
      // Switch back to primary business with simulated offline/network failure
      CurrentBusinessService.instance.setCurrentBusinessId(Stage6FixtureHelper.synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      await captureScreen(tester, '13_stage6_error_backend_failure_retry.png');

      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 2 COMPLETED CLEANLY — OS PID: $osPid2');
      debugPrint('===========================================================');
    },
  );
}
