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
      Directory('test_reports/stage1_dashboard_real_data/screenshots');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 350));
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
    'THREADSTOCK 5.0 — DASHBOARD STAGE 1: FRESH WORKSPACE ONBOARDING',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 1 VERIFICATION: FRESH WORKSPACE ONBOARDING (0 SALES)');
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
          'sales.view',
          'sales.create',
          'sales.refund',
          'purchasing.view',
          'transfers.view',
          'customers.view',
          'settings.view',
          'team.view',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(null);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await Future.delayed(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      await captureScreen(tester, '01_stage1_fresh_workspace_onboarding.png');
      debugPrint('✅ Scenario 1 Complete: Fresh workspace checklist captured.');
    },
  );
}
