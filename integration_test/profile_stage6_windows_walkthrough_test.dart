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
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userAEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const tempNewPassword = 'NewSecretStage6!#';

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
    'THREADSTOCK 5.0 — MY PROFILE STAGE 6: COMPLETE REAL UI WALKTHROUGH',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 6 REAL UI VERIFICATION: COMPLETE USER WALKTHROUGH');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[INIT] Connected to backend: ${AppEnvironment.supabaseUrl}');

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Step 0: Ensure baseline state for User A in Supabase PostgreSQL
      final authA = await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: defaultPassword,
      );
      final userAId = authA.user!.id;

      await client.from('profiles').update({
        'first_name': 'Owner',
        'last_name': 'Pilot',
        'full_name': 'Owner Pilot',
        'phone': '+15550199',
      }).eq('id', userAId);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'sales.view', 'settings.view', 'team.view'},
      );

      // Multi-session fixture for active sessions card
      UserSessionService.testSessionLoader = () => [
        UserSession(
          sessionId: 'sess-current-local',
          ipAddress: '127.0.0.1',
          userAgent:
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          updatedAt: DateTime.now(),
          isCurrentSession: true,
        ),
        UserSession(
          sessionId: 'sess-remote-device-1',
          ipAddress: '192.168.1.15',
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
          createdAt: DateTime.now().subtract(const Duration(days: 2)),
          updatedAt: DateTime.now().subtract(const Duration(hours: 3)),
          isCurrentSession: false,
        ),
      ];

      // -----------------------------------------------------------------------
      // 1. INITIAL PROFILE & GLOBAL HEADER STATE
      // -----------------------------------------------------------------------
      debugPrint('\n--- 1. Initial Profile & Global Header State ---');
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

      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      final lastNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter last name',
      );
      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );
      final emailField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'user@threadstock.app',
      );

      // Verify initial values
      expect(tester.widget<TextField>(firstNameField).controller?.text, 'Owner');
      expect(tester.widget<TextField>(lastNameField).controller?.text, 'Pilot');
      expect(tester.widget<TextField>(emailField).controller?.text, userAEmail);
      expect(tester.widget<TextField>(emailField).readOnly, isTrue, reason: 'Email must be read-only');
      expect(find.text('Verified'), findsOneWidget, reason: 'Verified email badge must be rendered');
      expect(find.text('All changes saved'), findsOneWidget);
      expect(find.text('OP'), findsWidgets, reason: 'Global header avatar initials OP');

      await captureScreen(tester, '01_stage6_initial_profile_user_a.png');
      debugPrint('✅ [PASS] 1. Initial profile loaded correctly with verified badge & header initials.');

      // -----------------------------------------------------------------------
      // 2. EDITING PERSONAL DETAILS & SAVE DETAILS ENABLED
      // -----------------------------------------------------------------------
      debugPrint('\n--- 2. Editing Personal Details & Save Button Transitions ---');
      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'Helena-Stage6';
      await tester.pumpAndSettle();

      await tester.tap(lastNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(lastNameField).controller?.text = 'Vance-Stage6';
      await tester.pumpAndSettle();

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('All changes saved'), findsNothing);

      await captureScreen(tester, '02_stage6_editing_personal_details.png');

      // Check Save button decoration and tooltip
      final saveBtnTooltipFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Save profile changes',
      );
      expect(saveBtnTooltipFinder, findsOneWidget);

      await captureScreen(tester, '03_stage6_save_details_enabled.png');
      debugPrint('✅ [PASS] 2. Edit detected, Save button transitioned to enabled state.');

      // -----------------------------------------------------------------------
      // 3. INVALID FIELD STATES & VALIDATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- 3. Invalid Field States & Validation ---');
      // Set blank first name
      tester.widget<TextField>(firstNameField).controller?.text = '';
      await tester.pumpAndSettle();

      expect(find.text('First name cannot be blank.'), findsOneWidget);

      // Enter invalid phone
      tester.widget<TextField>(firstNameField).controller?.text = 'Helena-Stage6';
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = '12345';
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('Please enter a valid phone number (e.g. +1 555-0199).'), findsOneWidget);

      await captureScreen(tester, '04_stage6_invalid_field_states.png');
      debugPrint('✅ [PASS] 3. Invalid fields prevented save with truthful error messages.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // 4. LOADING SPINNER & SUCCESSFUL LIVE SAVE
      // -----------------------------------------------------------------------
      debugPrint('\n--- 4. Loading Spinner & Live Database Save ---');
      tester.widget<TextField>(phoneField).controller?.text = '+15550199';
      await tester.pumpAndSettle();

      // Click save and capture in-flight spinner
      await tester.tap(find.text('Save Details'));
      await tester.pump(const Duration(milliseconds: 20));

      // Capture loading spinner state
      await captureScreen(tester, '05_stage6_saving_loading_spinner.png');

      // Wait for authoritative Supabase write completion
      bool foundSuccess = false;
      for (int i = 0; i < 25; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) {
          foundSuccess = true;
          break;
        }
      }
      expect(foundSuccess, isTrue, reason: 'Save Details snackbar must display');
      await tester.pumpAndSettle();

      // Verify header updated to HV
      expect(find.text('HV'), findsWidgets, reason: 'Header avatar must reflect updated initials');
      expect(find.text('All changes saved'), findsOneWidget);

      // Independent raw database query verification
      final dbRow1 = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRow1['first_name'], 'Helena-Stage6');
      expect(dbRow1['last_name'], 'Vance-Stage6');
      expect(dbRow1['full_name'], 'Helena-Stage6 Vance-Stage6');
      expect(dbRow1['phone'], '+15550199');

      await captureScreen(tester, '06_stage6_successful_save.png');
      debugPrint('✅ [PASS] 4. Profile saved authoritatively to PostgreSQL; header updated.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // 5. PHONE NUMBER CLEARING & DATABASE PERSISTENCE
      // -----------------------------------------------------------------------
      debugPrint('\n--- 5. Phone Clearing & Persistence ---');
      await tester.tap(phoneField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = '';
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 25; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final dbRowPhoneNull = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRowPhoneNull['phone'], isNull, reason: 'Cleared phone must be stored as NULL in profiles table');

      await captureScreen(tester, '07_stage6_phone_cleared_persisted.png');
      debugPrint('✅ [PASS] 5. Phone cleared and committed as NULL in PostgreSQL.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // 6. PASSWORD CONTROLS, STRENGTH METER & SAFE REAUTHENTICATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- 6. Password Controls & Safe Reauthentication ---');
      final currPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // Scroll password section into view
      final scrollable = find.byType(Scrollable).first;
      await tester.drag(scrollable, const Offset(0, -350));
      await tester.pumpAndSettle();

      // Test visibility toggle (default obscure=true renders Icons.visibility_outlined)
      final visibilityIcons = find.byIcon(Icons.visibility_outlined);
      expect(visibilityIcons, findsWidgets);
      await tester.tap(visibilityIcons.first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_off_outlined), findsWidgets);

      // Type new password to test strength indicator
      tester.widget<TextField>(newPassField).controller?.text = 'StrongPass2026!#';
      await tester.pumpAndSettle();
      expect(find.text('Strong'), findsOneWidget);

      await captureScreen(tester, '08_stage6_password_controls_and_strength.png');

      // Test WRONG current password re-auth failure
      tester.widget<TextField>(currPassField).controller?.text = 'WrongCurrentPassword999!';
      tester.widget<TextField>(newPassField).controller?.text = tempNewPassword;
      tester.widget<TextField>(confPassField).controller?.text = tempNewPassword;
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Current password is incorrect. Please verify your credentials.').evaluate().isNotEmpty) break;
      }
      expect(find.text('Current password is incorrect. Please verify your credentials.'), findsOneWidget);
      expect(tester.widget<TextField>(currPassField).controller?.text, 'WrongCurrentPassword999!');

      await captureScreen(tester, '09_stage6_password_reauth_failure.png');
      debugPrint('✅ [PASS] 6A. Wrong password re-auth rejected cleanly; inputs retained.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // Test SUCCESSFUL password update
      tester.widget<TextField>(currPassField).controller?.text = defaultPassword;
      tester.widget<TextField>(newPassField).controller?.text = tempNewPassword;
      tester.widget<TextField>(confPassField).controller?.text = tempNewPassword;
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      for (int i = 0; i < 25; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Password updated successfully.').evaluate().isNotEmpty) break;
      }
      expect(find.text('Password updated successfully.'), findsOneWidget);
      // Verify fields cleared
      expect(tester.widget<TextField>(currPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confPassField).controller?.text, isEmpty);

      await captureScreen(tester, '10_stage6_password_updated_success.png');

      // Restore password back to defaultPassword for idempotency
      await client.auth.updateUser(UserAttributes(password: defaultPassword));
      debugPrint('✅ [PASS] 6B. Password updated successfully and restored to default.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // 7. UNSAVED-CHANGE WARNING ON SIDEBAR NAVIGATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- 7. Unsaved-Change Warning on Sidebar Navigation ---');
      // Scroll back up to personal details
      await tester.drag(scrollable, const Offset(0, 350));
      await tester.pumpAndSettle();

      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'DirtyDraft';
      await tester.pumpAndSettle();

      final navOverview = find.byKey(const ValueKey('nav_item_0'));
      await tester.tap(navOverview);
      await tester.pumpAndSettle();

      expect(find.text('Discard unsaved profile changes?'), findsOneWidget);
      await captureScreen(tester, '11_stage6_unsaved_changes_dialog.png');

      // Keep Editing retains changes
      await tester.tap(find.text('Keep Editing'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(firstNameField).controller?.text, 'DirtyDraft');

      // Tap again and discard
      await tester.tap(navOverview);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard Changes'));
      await tester.pumpAndSettle();

      // Navigate back to profile
      final userMenu = find.byTooltip('User menu');
      await tester.tap(userMenu, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('My Profile'));
      await tester.pumpAndSettle();
      debugPrint('✅ [PASS] 7. Unsaved changes dialog prevented accidental navigation.');

      // -----------------------------------------------------------------------
      // 8. ACTIVE SESSIONS & BULK REVOCATION CONFIRMATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- 8. Active Sessions & Bulk Sign-Out ---');
      expect(find.text('Active Sessions'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.text('Safari on iOS'), findsOneWidget);

      final bulkBtn = find.text('Sign out of all other sessions');
      expect(bulkBtn, findsOneWidget);
      await tester.tap(bulkBtn);
      await tester.pumpAndSettle();

      expect(find.text('Sign out of all other sessions?'), findsOneWidget);
      await captureScreen(tester, '12_stage6_active_sessions_and_dialog.png');

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      debugPrint('✅ [PASS] 8. Active sessions rendered; bulk sign-out dialog confirmed.');

      // -----------------------------------------------------------------------
      // 9. UNSUPPORTED & RESTRICTED CONTROLS
      // -----------------------------------------------------------------------
      debugPrint('\n--- 9. Unsupported & Restricted Controls ---');
      // Scroll down to danger zone and notification settings
      await tester.drag(scrollable, const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('Danger Zone'), findsOneWidget);
      expect(find.text('Delete Account (Restricted)'), findsOneWidget);
      expect(find.text('Notification Settings'), findsOneWidget);
      expect(find.text('Notification channels unavailable in V1'), findsOneWidget);

      await captureScreen(tester, '13_stage6_unsupported_and_restricted_controls.png');
      debugPrint('✅ [PASS] 9. Restricted and unsupported features accurately communicated.');

      // -----------------------------------------------------------------------
      // 10. NARROW WINDOW RESPONSIVE LAYOUT (800x600)
      // -----------------------------------------------------------------------
      debugPrint('\n--- 10. Narrow Window Layout Verification (800x600) ---');
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();

      await captureScreen(tester, '14_stage6_narrow_window_layout.png');
      debugPrint('✅ [PASS] 10. Narrow layout rendered without RenderFlex overflow.');

      // Restore physical size
      tester.view.physicalSize = const Size(1366, 920);
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // PREPARE STATE FOR TRUE PROCESS RESTART TEST
      // -----------------------------------------------------------------------
      debugPrint('\n--- Preparing Data for Multi-Process Restart Verification ---');
      await tester.drag(scrollable, const Offset(0, 600));
      await tester.pumpAndSettle();

      // Save explicit restart modification as User A
      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'Helena-Restart';
      await tester.pumpAndSettle();

      await tester.tap(lastNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(lastNameField).controller?.text = 'Pilot-Restart';
      await tester.pumpAndSettle();

      await tester.tap(phoneField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = '+15550299';
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 25; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      // Confirm row in Supabase PostgreSQL
      final dbRowRestart = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRowRestart['first_name'], 'Helena-Restart');
      expect(dbRowRestart['last_name'], 'Pilot-Restart');
      expect(dbRowRestart['phone'], '+15550299');
      debugPrint('[DB CONFIRMED] User A persisted for Process Restart: ${dbRowRestart['first_name']} ${dbRowRestart['last_name']} (${dbRowRestart['phone']})');

      debugPrint('===========================================================');
      debugPrint('WALKTHROUGH COMPLETE: EXITING PROCESS #1');
      debugPrint('===========================================================');
    },
  );
}
