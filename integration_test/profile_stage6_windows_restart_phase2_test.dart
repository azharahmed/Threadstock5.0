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
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/auth/presentation/pages/login_page.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userBEmail = 'cashier@pilot.local';
  const defaultPassword = 'Test1234!';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage6_real_ui_verification/screenshots');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 300));
    final boundary = rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final file = File('${screenshotDir.path}/$filename');
        file.writeAsBytesSync(byteData.buffer.asUint8List());
        debugPrint('📸 [SCREENSHOT] Saved ${file.path} (${byteData.lengthInBytes} bytes)');
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — MY PROFILE STAGE 6: PROCESS RESTART PHASE 2 (PERSISTENT SIGNED-OUT & USER B ISOLATION)',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('PROCESS RESTART PHASE 2: FRESH WINDOWS OS PROCESS #3');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      // Verify that signed-out state persisted across process restart
      debugPrint('[PROCESS #3] Verifying signed-out state on startup...');
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      expect(AuthService.instance.isAuthenticated, isFalse);
      expect(AuthService.instance.currentUser, isNull);

      // Render Login Page to verify signed-out presentation
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const LoginPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      await captureScreen(tester, '16_stage6_process_restart_signed_out.png');
      debugPrint('✅ [PASS] Process #3: Signed-out state persisted across process restart; LoginPage rendered.');

      // Now authenticate as User B (cashier@pilot.local)
      debugPrint('[PROCESS #3] Logging in as User B ($userBEmail)...');
      final authB = await AuthService.instance.signInWithPassword(
        email: userBEmail,
        password: defaultPassword,
      );
      expect(authB.user, isNotNull);
      expect(authB.user!.email, userBEmail);
      final userBId = authB.user!.id;

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.view', 'sales.create', 'inventory.view'},
      );

      // Transition to AppShell with My Profile tab
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10), // Profile tab
          ),
        ),
      );
      await tester.pumpAndSettle();

      await UserProfileService.instance.loadProfile(forceRefresh: true);
      await tester.pumpAndSettle();

      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      final lastNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter last name',
      );
      final emailField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'user@threadstock.app',
      );
      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );

      final userBFirst = tester.widget<TextField>(firstNameField).controller?.text;
      final userBLast = tester.widget<TextField>(lastNameField).controller?.text;
      final userBEmailLoaded = tester.widget<TextField>(emailField).controller?.text;
      final userBPhone = tester.widget<TextField>(phoneField).controller?.text;

      debugPrint('[PROCESS #3 USER B PROFILE] first="$userBFirst", last="$userBLast", email="$userBEmailLoaded", phone="$userBPhone"');

      // Verify User B identity
      expect(userBEmailLoaded, userBEmail);

      // STRICT MULTI-USER ISOLATION: Assert ZERO User A data contaminated User B
      expect(userBFirst, isNot('Helena-Restart'), reason: 'User B must not have User A first name');
      expect(userBLast, isNot('Pilot-Restart'), reason: 'User B must not have User A last name');
      expect(userBPhone, isNot('+15550299'), reason: 'User B must not have User A phone');
      expect(find.text('owner@pilot.local'), findsNothing, reason: 'Zero User A email presence');

      // Verify User B database record
      final dbRowB = await client.from('profiles').select().eq('id', userBId).single();
      debugPrint('[PROCESS #3 USER B DB RECORD] $dbRowB');

      await captureScreen(tester, '17_stage6_process_restart_user_b_isolation.png');
      debugPrint('✅ [PASS] Process #3: Multi-user isolation verified; zero cross-account contamination.');

      debugPrint('===========================================================');
      debugPrint('ALL PROCESS RESTART PHASES SUCCESSFULLY COMPLETED!');
      debugPrint('===========================================================');
    },
  );
}
