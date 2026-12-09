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
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
  const warehouseLocationId = '33333333-3333-3333-3333-333333333333';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/stage4_dashboard_real_persistence/screenshots');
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
    'THREADSTOCK 5.0 — DASHBOARD STAGE 4: PROCESS #2 (RESTART RESTORE & INTERACTIONS)',
    (tester) async {
      final osPid = pid;
      debugPrint('===========================================================');
      debugPrint('PROCESS #2 STARTING (FRESH OS PROCESS) — OS PID: $osPid');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // 1. Authenticate as Owner
      debugPrint('[Process #2] Authenticating as Owner...');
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

      // Mount AppShell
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

      // 2. VERIFY SAVED CUSTOM LAYOUT RESTORED FROM DISK
      debugPrint('[Process #2] Verifying custom layout persisted across process restart...');
      expect(DashboardLayoutService.instance.hasUserSavedLayout, isTrue);
      expect(
        DashboardLayoutService.instance.currentLayout.any(
          (w) => w.type == DashboardWidgetType.globalSearch,
        ),
        isFalse,
      );

      await captureScreen(
        tester,
        '03_stage4_process2_restart_custom_layout_restored.png',
      );

      // 3. NAVIGATION AWAY & RETURN
      debugPrint('[Process #2] Navigating away to Inventory and returning...');
      final inventoryNav = find.text('Inventory');
      if (inventoryNav.evaluate().isNotEmpty) {
        await tester.tap(inventoryNav.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));

        final overviewNav = find.text('Overview');
        if (overviewNav.evaluate().isNotEmpty) {
          await tester.tap(overviewNav.first);
          await tester.pumpAndSettle(const Duration(seconds: 1));
        }
      }

      await captureScreen(
        tester,
        '04_stage4_process2_navigation_and_return.png',
      );

      // 4. LOCATION SWITCH & RETURN
      debugPrint('[Process #2] Testing Location switching...');
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      CurrentBusinessService.instance.setSelectedLocation(warehouseLocationId);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      CurrentBusinessService.instance.setSelectedLocation(null); // All locations
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await captureScreen(
        tester,
        '05_stage4_process2_location_switch_and_return.png',
      );

      // 5. PERIOD SWITCH & RETURN
      debugPrint('[Process #2] Testing Period filter switching...');
      final tab30D = find.widgetWithText(InkWell, '30D');
      if (tab30D.evaluate().isNotEmpty) {
        await tester.tap(tab30D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      final tab90D = find.widgetWithText(InkWell, '90D');
      if (tab90D.evaluate().isNotEmpty) {
        await tester.tap(tab90D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      final tab7D = find.widgetWithText(InkWell, '7D');
      if (tab7D.evaluate().isNotEmpty) {
        await tester.tap(tab7D.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      await captureScreen(
        tester,
        '06_stage4_process2_period_switch_and_return.png',
      );

      // 6. RESET TO DEFAULT AND PERSIST
      debugPrint('[Process #2] Resetting layout to default...');
      await DashboardLayoutService.instance.resetToDefault();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(DashboardLayoutService.instance.hasUserSavedLayout, isFalse);
      expect(
        DashboardLayoutService.instance.currentLayout.any(
          (w) => w.type == DashboardWidgetType.globalSearch,
        ),
        isTrue,
      );

      await captureScreen(
        tester,
        '07_stage4_process2_reset_to_default_persisted.png',
      );

      debugPrint('===========================================================');
      debugPrint('[Process #2] COMPLETED SUCCESSFULLY — OS PID: $osPid');
      debugPrint('===========================================================');
    },
  );
}
