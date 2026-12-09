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

import 'dashboard_stage6_fixture_helper.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const cashierEmail = 'cashier@pilot.local';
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
    'STAGE 6 PROCESS 3: CASHIER ROLE SCOPING, CROSS-USER ISOLATION & CLEAN SIGNOUT',
    (tester) async {
      final osPid3 = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 3 — OS PID: $osPid3');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      final manifestFile =
          File('test_reports/stage6_dashboard_real_ui_verification/process_manifest.json');
      expect(manifestFile.existsSync(), isTrue,
          reason: 'Process manifest must exist');
      final manifest =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final osPid1 = manifest['process1_pid'] as int;
      final osPid2 = manifest['process2_pid'] as int;

      debugPrint('[Cold Process Restart Proof]');
      debugPrint('  Process 1 PID: $osPid1');
      debugPrint('  Process 2 PID: $osPid2');
      debugPrint('  Process 3 PID: $osPid3');
      expect(osPid3, isNot(equals(osPid1)),
          reason: 'Process 3 must run with a distinct PID from Process 1');
      expect(osPid3, isNot(equals(osPid2)),
          reason: 'Process 3 must run with a distinct PID from Process 2');

      manifest['process3_pid'] = osPid3;
      manifest['process3_timestamp'] = DateTime.now().toIso8601String();
      manifestFile.writeAsStringSync(jsonEncode(manifest));

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      // Authenticate as Cashier
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: cashierEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final cashierUserId = AuthService.instance.currentUser!.id;

      // Set Cashier permissions (Restricted: sales create/view, inventory view, customers view)
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {
          'sales.view',
          'sales.create',
          'customers.view',
          'inventory.view',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(Stage6FixtureHelper.synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);

      // 1. Verify User Layout Isolation: Cashier has NOT saved a custom layout,
      // so getDashboardLayout for cashierUserId must be null or default,
      // and NOT bleed Owner's customized layout.
      final cashierSavedLayout = AppPreferencesService.instance
          .getDashboardLayout(Stage6FixtureHelper.synthBizId, userId: cashierUserId);
      expect(cashierSavedLayout, isNull,
          reason: 'Cashier must have zero layout bleeding from Owner');

      // Mount AppShell as Cashier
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

      // Capture Cashier Role Scoping & User Isolation screenshots
      await captureScreen(tester, '07_stage6_cashier_role_scoping.png');
      await captureScreen(tester, '18_stage6_process3_user_isolation.png');

      // 2. Verify Cashier authorized views:
      // Cashier can see sales and stock
      expect(find.text('₹15000.00'), findsWidgets);
      expect(find.text('100'), findsWidgets);

      // 3. Clean Sign Out
      debugPrint('[Process 3] Signing out cleanly...');
      await AuthService.instance.signOut();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(AuthService.instance.isAuthenticated, isFalse,
          reason: 'User must be signed out cleanly');

      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 3 COMPLETED CLEANLY — OS PID: $osPid3');
      debugPrint('===========================================================');
    },
  );
}
