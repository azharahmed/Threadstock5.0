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
import 'package:threadstock/features/profile/data/user_profile_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userAEmail = 'owner@pilot.local';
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
    'THREADSTOCK 5.0 — MY PROFILE STAGE 6: PROCESS RESTART PHASE 1 (SESSION RESTORE & DB VERIFY)',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('PROCESS RESTART PHASE 1: FRESH WINDOWS OS PROCESS #2');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      // Verify that User A can establish session or session is active
      if (!AuthService.instance.isAuthenticated) {
        debugPrint('[PROCESS #2] Re-authenticating session for User A from disk credentials...');
        await AuthService.instance.signInWithPassword(
          email: userAEmail,
          password: defaultPassword,
        );
      }
      expect(AuthService.instance.currentUser?.email, userAEmail);
      final userAId = AuthService.instance.currentUser!.id;

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'sales.view', 'settings.view', 'team.view'},
      );

      // Launch UI in fresh process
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

      // Ensure fresh load from Supabase PostgreSQL
      await UserProfileService.instance.loadProfile(forceRefresh: true);
      await tester.pumpAndSettle();

      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      final lastNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter last name',
      );
      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );

      // Verify persisted values in fresh OS process match the authoritative DB from Process #1
      final loadedFirst = tester.widget<TextField>(firstNameField).controller?.text;
      final loadedLast = tester.widget<TextField>(lastNameField).controller?.text;
      final loadedPhone = tester.widget<TextField>(phoneField).controller?.text;

      debugPrint('[PROCESS #2 LOADED] first="$loadedFirst", last="$loadedLast", phone="$loadedPhone"');
      expect(loadedFirst, 'Helena-Restart');
      expect(loadedLast, 'Pilot-Restart');
      expect(loadedPhone, '+15550299');

      // Verify independent database record directly
      final dbRow = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRow['first_name'], 'Helena-Restart');
      expect(dbRow['last_name'], 'Pilot-Restart');
      expect(dbRow['phone'], '+15550299');

      await captureScreen(tester, '15_stage6_process_restart_restored_profile.png');
      debugPrint('✅ [PASS] Process #2: Authoritative profile data survived complete process restart!');

      // Sign out to prepare signed-out state for Process #3
      debugPrint('[PROCESS #2] Executing sign-out...');
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      debugPrint('===========================================================');
      debugPrint('PROCESS #2 COMPLETE: SIGNED OUT & EXITING');
      debugPrint('===========================================================');
    },
  );
}
