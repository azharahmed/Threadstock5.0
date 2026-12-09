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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';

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
    'THREADSTOCK 5.0 — DASHBOARD STAGE 4: FINAL RECONCILED WINDOWS PERSISTENCE',
    (tester) async {
      final osPid = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 4 RECONCILIATION WINDOWS TEST — OS PID: $osPid');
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
      debugPrint('[Windows Reconciliation] Authenticating as Owner...');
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

      // Capture mature dashboard state
      await captureScreen(tester, '01_stage4_final_reconciled_dashboard_windows.png');

      // Verify on-screen reconciled financial data:
      // Net Sales = ₹9500.00 (from 950000 minor)
      expect(find.text('₹9500.00'), findsOneWidget, reason: "Today's Sales must display Net Sales ₹9500.00");

      debugPrint('===========================================================');
      debugPrint('[Windows Reconciliation] COMPLETED SUCCESSFULLY — OS PID: $osPid');
      debugPrint('===========================================================');
    },
  );
}
