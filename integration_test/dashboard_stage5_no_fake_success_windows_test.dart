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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage5_no_fake_success/screenshots');
  final artifactDir = Directory('C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 600));
    final boundary = rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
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

        debugPrint('📸 [SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)');
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — DASHBOARD STAGE 5: NO FAKE SUCCESS WINDOWS VERIFICATION',
    (tester) async {
      final osPid = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 5 NO FAKE SUCCESS WINDOWS TEST — OS PID: $osPid');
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
      debugPrint('[Stage 5 Windows] Authenticating as Owner...');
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

      const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);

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
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // 1. Capture mature dashboard state (Screen 1)
      await captureScreen(tester, '01_stage5_financial_integrity_dashboard_windows.png');

      // Verify on-screen Net Sales
      expect(find.text('₹9500.00'), findsOneWidget, reason: "Today's Sales must reflect Net Sales ₹9500.00");

      // 2. Test Manual Refresh honest feedback (Screen 2)
      debugPrint('[Stage 5 Windows] Triggering manual refresh...');
      final refreshBtn = find.byKey(const ValueKey('dashboard_manual_refresh_button'));
      expect(refreshBtn, findsOneWidget);
      await tester.tap(refreshBtn);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      await captureScreen(tester, '02_stage5_refresh_honest_feedback_windows.png');

      // 3. Test Layout Save Failure Rollback (Screen 3)
      debugPrint('[Stage 5 Windows] Testing Layout Save Failure rollback...');
      final customizeBtn = find.byKey(const ValueKey('dashboard_customize_button'));
      expect(customizeBtn, findsOneWidget);
      await tester.tap(customizeBtn);
      await tester.pumpAndSettle();

      final layoutService = DashboardLayoutService.instance;
      expect(layoutService.isCustomizing, isTrue);

      // Remove a widget to make layout dirty
      await layoutService.removeWidget(DashboardWidgetType.quickActions, businessId: pilotBusinessId, userId: AuthService.instance.currentUser?.id);
      expect(layoutService.isDirty, isTrue);
      await tester.pumpAndSettle();

      // Simulate disk write failure
      AppPreferencesService.saveFailureSimulatedForTesting = true;

      final saveLayoutBtn = find.byKey(const ValueKey('customize_toolbar_save_button'));
      expect(saveLayoutBtn, findsOneWidget);
      await tester.tap(saveLayoutBtn);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Verify layout is still dirty, not saved, and error snackbar is shown
      expect(layoutService.isDirty, isTrue);
      expect(find.textContaining("couldn't save your dashboard layout"), findsOneWidget);
      expect(find.text('Layout saved'), findsNothing);

      await captureScreen(tester, '03_stage5_layout_save_failure_rollback_windows.png');

      // 4. Test Recovery from Failure (Screen 4)
      debugPrint('[Stage 5 Windows] Testing Layout Save recovery...');
      AppPreferencesService.saveFailureSimulatedForTesting = false;

      await tester.tap(saveLayoutBtn);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(layoutService.isDirty, isFalse);
      expect(find.text('Layout saved'), findsOneWidget);

      await captureScreen(tester, '04_stage5_layout_save_recovery_windows.png');

      // Clean up layout back to default
      await layoutService.resetToDefault(businessId: pilotBusinessId, userId: AuthService.instance.currentUser?.id);
      await tester.pumpAndSettle();

      debugPrint('===========================================================');
      debugPrint('[Stage 5 Windows] COMPLETED SUCCESSFULLY — OS PID: $osPid');
      debugPrint('===========================================================');
    },
  );
}
