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
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userAEmail = 'test.user.alpha.2026@mailinator.com';
  const userBEmail = 'test.user.bravo.2026@mailinator.com';
  const commonPassword = 'Password123!#';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage1_acceptance/screenshots');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 300));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final file = File('${screenshotDir.path}/$filename');
        file.writeAsBytesSync(byteData.buffer.asUint8List());
        debugPrint(
            '📸 [SCREENSHOT] Saved ${file.path} (${byteData.lengthInBytes} bytes)');
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — MY PROFILE STAGE 1 ACCEPTANCE (WINDOWS CLIENT TO SUPABASE)',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 1 FINAL ACCEPTANCE: REAL WINDOWS UI TO SUPABASE VERIFICATION');
      debugPrint('===========================================================');

      // -----------------------------------------------------------------------
      // STEP 0: Supabase Client Initialized against Isolated Test Backend
      // -----------------------------------------------------------------------
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[STEP 0] Connected to test backend: ${AppEnvironment.supabaseUrl}');

      // Clean start: ensure signed out
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // -----------------------------------------------------------------------
      // STEP 1: Authenticate User A against Test Backend
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 1: Authenticating User A ($userAEmail) ---');
      final authResA = await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: commonPassword,
      );
      expect(authResA.user, isNotNull);
      final userA = authResA.user!;
      final userAId = userA.id;
      debugPrint('[AUTH] User A Authenticated: UID = $userAId');

      // Ensure initial fixture cleanliness for idempotency
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userAId);

      // Query raw database row from public.profiles
      final rawProfileA = await client
          .from('profiles')
          .select()
          .eq('id', userAId)
          .single();
      debugPrint('[DB ROW User A] ${jsonEncode(rawProfileA)}');
      debugPrint('[AUTH METADATA User A] ${jsonEncode(userA.userMetadata)}');

      expect(rawProfileA['first_name'], 'Amelie');
      expect(rawProfileA['last_name'], 'Poulain');
      expect(rawProfileA['email'], userAEmail);

      // Pump AppShell(initialIndex: 10) inside MaterialApp
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // Verify User A exact values rendered in running UI:
      // 1. My Profile fields
      expect(find.text('Amelie'), findsOneWidget);
      expect(find.text('Poulain'), findsOneWidget);
      expect(find.text(userAEmail), findsOneWidget);
      expect(find.text('+1 555-0199'), findsWidgets); // Summary card & form field
      expect(find.text('Verified'), findsOneWidget);

      // 2. Profile initials badge
      expect(find.text('AP'), findsWidgets); // Avatar in profile & header

      // 3. Global Header consistency: shows "Amelie Poulain" and "AP"
      expect(find.text('Amelie Poulain'), findsWidgets);

      // 4. Strict check: ZERO hardcoded Admin User fallbacks
      expect(find.text('Admin User'), findsNothing);
      expect(find.text('admin@threadstock.app'), findsNothing);
      expect(find.text('+91 98765 43210'), findsNothing);

      // 5. Password fields strictly empty
      final currentPassField = find.widgetWithText(TextField, 'Current Password');
      if (currentPassField.evaluate().isNotEmpty) {
        final tf = tester.widget<TextField>(currentPassField);
        expect(tf.controller?.text.isEmpty, isTrue);
      }

      await captureScreen(tester, '01_user_a_my_profile_and_header.png');
      debugPrint('✅ [PASS] User A displays exact persisted profile and header initials.');

      // -----------------------------------------------------------------------
      // STEP 1B: Verify Unchanged Save Details Behavior
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 1B: Verifying Save Details with unchanged data ---');
      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('No changes detected to update.'), findsOneWidget);
      expect(find.text('Profile details updated successfully.'), findsNothing);
      debugPrint('✅ [PASS] Save Details correctly refuses to report success on unchanged data.');

      // -----------------------------------------------------------------------
      // STEP 2: Real Profile Edit & Persistence to Database
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 2: Real Profile Edit & Persistence to Database ---');
      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstNameField, 'Amelie-Claire');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pump();

      // Poll until the success snackbar appears (up to 5 seconds for network I/O)
      bool foundSuccessSnackbar = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) {
          foundSuccessSnackbar = true;
          break;
        }
      }
      expect(
        foundSuccessSnackbar,
        isTrue,
        reason: 'Expected "Profile details updated successfully." snackbar after save',
      );
      await Future.delayed(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify live database record was actually mutated on Supabase
      final updatedDbProfileA = await client
          .from('profiles')
          .select()
          .eq('id', userAId)
          .single();
      debugPrint('[DB ROW User A Updated] ${jsonEncode(updatedDbProfileA)}');
      expect(updatedDbProfileA['first_name'], 'Amelie-Claire');
      expect(updatedDbProfileA['full_name'], 'Amelie-Claire Poulain');

      await captureScreen(tester, '02_user_a_updated_amelie_claire.png');
      debugPrint('✅ [PASS] Profile edit persisted to real Supabase database.');

      // -----------------------------------------------------------------------
      // STEP 2B: Refresh and Restart Simulation
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 2B: Refresh and Restart verification for User A ---');
      UserProfileService.instance.clear();
      expect(UserProfileService.instance.currentProfile, isNull);

      // Reload profile afresh from Supabase
      await UserProfileService.instance.loadProfile();
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Amelie-Claire'), findsOneWidget);
      expect(find.text('Poulain'), findsOneWidget);
      expect(find.text(userAEmail), findsOneWidget);
      expect(find.text('+1 555-0199'), findsWidgets);
      expect(find.text('AP'), findsWidgets);

      await captureScreen(tester, '02b_user_a_reloaded_from_supabase.png');
      debugPrint('✅ [PASS] Refresh and restart reloads persisted updated profile from Supabase.');

      // Restore first name for idempotency
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userAId);
      debugPrint('[FIXTURE RESTORE] User A profile restored to Amelie.');

      // -----------------------------------------------------------------------
      // STEP 3: Logout and Account Switching
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 3: Logout and Account Switching ---');
      await AuthService.instance.signOut();
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify UserProfileService cleared
      expect(UserProfileService.instance.currentProfile, isNull);
      debugPrint('[AUTH] User A Signed out. Cache cleared.');

      await captureScreen(tester, '03_logout_cleared_state.png');
      debugPrint('✅ [PASS] Logout cleared previous user profile details.');

      // -----------------------------------------------------------------------
      // STEP 4: Authenticate User B against Test Backend
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 4: Authenticating User B ($userBEmail) ---');
      final authResB = await AuthService.instance.signInWithPassword(
        email: userBEmail,
        password: commonPassword,
      );
      expect(authResB.user, isNotNull);
      final userB = authResB.user!;
      final userBId = userB.id;
      debugPrint('[AUTH] User B Authenticated: UID = $userBId');

      // Query raw database row from public.profiles
      final rawProfileB = await client
          .from('profiles')
          .select()
          .eq('id', userBId)
          .single();
      debugPrint('[DB ROW User B] ${jsonEncode(rawProfileB)}');
      debugPrint('[AUTH METADATA User B] ${jsonEncode(userB.userMetadata)}');

      expect(rawProfileB['first_name'], 'Gianni');
      expect(rawProfileB['last_name'], 'Verso');
      expect(rawProfileB['email'], userBEmail);

      // Re-pump AppShell for User B
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // Verify User B exact values rendered in running UI:
      expect(find.text('Gianni'), findsOneWidget);
      expect(find.text('Verso'), findsOneWidget);
      expect(find.text(userBEmail), findsOneWidget);
      expect(find.text('+1 555-0288'), findsWidgets); // Summary card & form field
      expect(find.text('Verified'), findsOneWidget);

      // Profile initials & Header initials
      expect(find.text('GV'), findsWidgets);
      expect(find.text('Gianni Verso'), findsWidgets);

      // Strict check: ZERO User A remnants
      expect(find.text('Amelie'), findsNothing);
      expect(find.text('Poulain'), findsNothing);
      expect(find.text(userAEmail), findsNothing);
      expect(find.text('AP'), findsNothing);

      // Strict check: ZERO Admin User fallbacks
      expect(find.text('Admin User'), findsNothing);
      expect(find.text('admin@threadstock.app'), findsNothing);
      expect(find.text('+91 98765 43210'), findsNothing);

      await captureScreen(tester, '04_user_b_my_profile_and_header.png');
      debugPrint('✅ [PASS] User B displays exact persisted profile and header initials without User A leakage.');

      // -----------------------------------------------------------------------
      // STEP 5: Genuine Network Error Handling
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 5: Verifying Network Error Handling ---');
      UserProfileService.testProfileLoader = () => throw const SocketException('Network connection failed');
      UserProfileService.instance.clear();

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: AppShell(
              key: UniqueKey(),
              initialIndex: 10,
            ),
          ),
        ),
      );
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // Profile page displays genuine error state banner
      expect(
        find.textContaining('Could not load profile'),
        findsOneWidget,
      );
      // Still ZERO Admin User fallback
      expect(find.text('Admin User'), findsNothing);

      await captureScreen(tester, '05_network_failure_genuine_error.png');
      debugPrint('✅ [PASS] Network failure displays genuine error banner and avoids fake demo records.');

      // Clean up testing error
      UserProfileService.resetForTesting();
      await AuthService.instance.signOut();
      debugPrint('\n===========================================================');
      debugPrint('STAGE 1 FINAL ACCEPTANCE VERIFIED WITH REAL CLIENT EVIDENCE');
      debugPrint('===========================================================');
    },
  );
}
