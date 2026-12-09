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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userEmail = 'test.user.alpha.2026@mailinator.com';
  const originalPassword = 'Password123!#';
  const temporaryPassword = 'TempPassword2026!#';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage2_actions/screenshots');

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
    'THREADSTOCK 5.0 — MY PROFILE STAGE 2 REAL ACTIONS (WINDOWS CLIENT TO SUPABASE)',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 2 ACTIONS: REAL WINDOWS UI & BACKEND VERIFICATION');
      debugPrint('===========================================================');

      // -----------------------------------------------------------------------
      // STEP 0: Supabase Client Initialized against Isolated Test Backend
      // -----------------------------------------------------------------------
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[STEP 0] Connected to test backend: ${AppEnvironment.supabaseUrl}');

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // -----------------------------------------------------------------------
      // STEP 1: Authenticate Test User A
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 1: Authenticating User A ($userEmail) ---');
      final authRes = await AuthService.instance.signInWithPassword(
        email: userEmail,
        password: originalPassword,
      );
      expect(authRes.user, isNotNull);
      final user = authRes.user!;
      final userId = user.id;
      debugPrint('[AUTH] User Authenticated: UID = $userId');

      // Reset profile fixture for idempotency
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userId);

      // Launch Profile Page in AppShell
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

      await captureScreen(tester, '01_initial_profile_page.png');
      debugPrint('✅ Initial Profile page rendered.');

      // -----------------------------------------------------------------------
      // STEP 2: Verify Action 1 — Save Details (Unchanged Guard)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 2: Verifying Save Details Unchanged Guard ---');
      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('No changes detected to update.'), findsOneWidget);
      expect(find.text('Profile details updated successfully.'), findsNothing);
      await captureScreen(tester, '02_save_details_unchanged.png');
      debugPrint('✅ [PASS] Action 1A: Save Details correctly prevents false unchanged updates.');

      // -----------------------------------------------------------------------
      // STEP 3: Verify Action 1 — Save Details (Real Modification & Persistence)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 3: Verifying Save Details Real Mutation ---');
      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstNameField, 'Amelie-Claire');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pump();

      bool foundSaveSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) {
          foundSaveSuccess = true;
          break;
        }
      }
      expect(foundSaveSuccess, isTrue);
      await Future.delayed(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Verify mutation in database
      final updatedProfile = await client
          .from('profiles')
          .select()
          .eq('id', userId)
          .single();
      expect(updatedProfile['first_name'], 'Amelie-Claire');
      debugPrint('[DB] Profile first_name verified in database: ${updatedProfile['first_name']}');
      await captureScreen(tester, '03_save_details_success.png');
      debugPrint('✅ [PASS] Action 1B: Save Details persisted to Supabase database.');

      // Cleanly restore fixture
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userId);
      debugPrint('[FIXTURE] Restored first_name to Amelie.');

      // -----------------------------------------------------------------------
      // STEP 4: Verify Action 3 — Password Visibility Toggles
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 4: Verifying Password Visibility Toggles ---');
      final curPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      await tester.enterText(curPassField, 'Secret123');
      await tester.enterText(newPassField, 'NewSecret2026!');
      await tester.enterText(confPassField, 'NewSecret2026!');
      await tester.pump();

      // Check initially obscured
      expect(tester.widget<TextField>(curPassField).obscureText, isTrue);
      expect(tester.widget<TextField>(newPassField).obscureText, isTrue);
      expect(tester.widget<TextField>(confPassField).obscureText, isTrue);

      final visibilityButtons = find.byType(IconButton);
      expect(visibilityButtons, findsNWidgets(3));

      // Toggle current password
      await tester.tap(visibilityButtons.at(0));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(curPassField).obscureText, isFalse);
      expect(tester.widget<TextField>(newPassField).obscureText, isTrue);

      // Toggle new password
      await tester.tap(visibilityButtons.at(1));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(newPassField).obscureText, isFalse);

      // Toggle current back to obscured
      await tester.tap(visibilityButtons.at(0));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(curPassField).obscureText, isTrue);

      await captureScreen(tester, '04_password_visibility_toggles.png');
      debugPrint('✅ [PASS] Action 3: Password visibility toggles operate correctly without disclosure.');

      // -----------------------------------------------------------------------
      // STEP 5: Verify Password Strength Meter Dynamics
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 5: Verifying Dynamic Password Strength Meter ---');
      await tester.enterText(newPassField, 'abc');
      await tester.pump();
      expect(find.text('Empty'), findsOneWidget);

      await tester.enterText(newPassField, 'password8');
      await tester.pump();
      expect(find.text('Fair'), findsOneWidget);

      await tester.enterText(newPassField, 'Password8#Strong');
      await tester.pump();
      expect(find.text('Strong'), findsOneWidget);
      await captureScreen(tester, '05_password_strength_strong.png');
      debugPrint('✅ [PASS] Password strength meter reacts dynamically to complexity.');

      // -----------------------------------------------------------------------
      // STEP 6: Verify Action 2 — Update Password (Wrong Current Password Re-auth Failure)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 6: Verifying Update Password Re-authentication Failure ---');
      await tester.enterText(curPassField, 'WrongCurrentPass999!');
      await tester.enterText(newPassField, temporaryPassword);
      await tester.enterText(confPassField, temporaryPassword);
      await tester.pump();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      bool foundPassError = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.text('Current password is incorrect. Please verify your credentials.').evaluate().isNotEmpty) {
          foundPassError = true;
          break;
        }
      }
      expect(foundPassError, isTrue);
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await captureScreen(tester, '06_password_wrong_current_failure.png');
      debugPrint('✅ [PASS] Action 2A: Update Password rejects wrong current password securely.');

      // -----------------------------------------------------------------------
      // STEP 7: Verify Action 2 — Update Password (Success & Reversion)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 7: Verifying Update Password Real Mutation & Rollback ---');
      await tester.enterText(curPassField, originalPassword);
      await tester.enterText(newPassField, temporaryPassword);
      await tester.enterText(confPassField, temporaryPassword);
      await tester.pump();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      bool foundPassSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.text('Password updated successfully.').evaluate().isNotEmpty) {
          foundPassSuccess = true;
          break;
        }
      }
      expect(foundPassSuccess, isTrue);
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Confirm inputs were cleared
      expect(tester.widget<TextField>(curPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confPassField).controller?.text, isEmpty);
      await captureScreen(tester, '07_password_updated_success.png');
      debugPrint('✅ [PASS] Action 2B: Password updated successfully via real Supabase Auth.');

      // ROLLBACK PASSWORD BACK TO originalPassword TO PRESERVE TEST ACCOUNT INTEGRITY
      debugPrint('[CLEANUP] Reverting password back to original fixture password...');
      await client.auth.updateUser(UserAttributes(password: originalPassword));
      debugPrint('✅ Password rolled back to original: $originalPassword');

      // -----------------------------------------------------------------------
      // STEP 8: Verify Action 4 — Email Field Read-Only Behavior
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 8: Verifying Email Field Read-Only Behavior ---');
      final emailField = find.widgetWithText(TextField, userEmail);
      expect(emailField, findsOneWidget);
      final emailWidget = tester.widget<TextField>(emailField);
      expect(emailWidget.readOnly, isTrue);
      expect(find.text('Managed by authentication provider.'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      debugPrint('✅ [PASS] Action 4: Email field is strictly read-only with verified auth badge.');

      // -----------------------------------------------------------------------
      // STEP 9: Verify Action 5 — Photo Upload / Remove Honestly Disabled
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 9: Verifying Photo Upload/Remove Honestly Disabled ---');
      expect(find.text('Upload photo'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(
        find.text(
          'Dedicated avatar bucket is not configured. Profile photo storage is disabled.',
        ),
        findsOneWidget,
      );
      debugPrint('✅ [PASS] Action 5: Profile photo upload and remove are honestly disabled.');

      // -----------------------------------------------------------------------
      // STEP 10: Verify Action 6 — Active Sessions Real Device Presence
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 10: Verifying Active Sessions Real Listing ---');
      expect(find.text('Active Sessions'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      debugPrint('✅ [PASS] Action 6: Active session accurately represents current authenticated client.');

      // -----------------------------------------------------------------------
      // STEP 11: Verify Action 7 — Notification Settings Honestly Unavailable
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 11: Verifying Notification Settings Unavailable in V1 ---');
      expect(find.text('Notification Settings'), findsOneWidget);
      expect(
        find.text('Notification channels unavailable in V1'),
        findsOneWidget,
      );
      expect(find.text('Unavailable in V1'), findsOneWidget);
      // Zero toggles
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      debugPrint('✅ [PASS] Action 7: Notification settings honestly unavailable in V1.');

      // -----------------------------------------------------------------------
      // STEP 12: Verify Action 8 — Danger Zone Delete Account Restricted
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 12: Verifying Danger Zone Delete Account Restricted ---');
      final deleteBtnFinder = find.widgetWithText(
        OutlinedButton,
        'Delete Account (Restricted)',
      );
      expect(deleteBtnFinder, findsOneWidget);
      final deleteBtn = tester.widget<OutlinedButton>(deleteBtnFinder);
      expect(deleteBtn.onPressed, isNull);
      await captureScreen(tester, '08_danger_zone_restricted.png');
      debugPrint('✅ [PASS] Action 8: Danger zone delete account is safely restricted.');

      debugPrint('\n===========================================================');
      debugPrint('STAGE 2 ACTIONS ACCEPTANCE: ALL CONTROLS VERIFIED PASS');
      debugPrint('===========================================================');
    },
  );
}
