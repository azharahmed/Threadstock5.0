import 'dart:async';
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
import 'package:threadstock/features/profile/data/user_profile_repository.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';
import 'package:threadstock/features/profile/presentation/pages/profile_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userAEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage5_no_fake_success/screenshots');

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
    'THREADSTOCK 5.0 — MY PROFILE STAGE 5 NO FAKE SUCCESS LIVE WINDOWS ACCEPTANCE',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 5 NO FAKE SUCCESS: LIVE WINDOWS UI VERIFICATION');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[INIT] Connected to backend: ${AppEnvironment.supabaseUrl}');

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Reset baseline profile data for User A
      final authA = await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: defaultPassword,
      );
      final userAId = authA.user!.id;
      await client.from('profiles').update({
        'first_name': 'Owner',
        'last_name': 'Pilot',
        'full_name': 'Owner Pilot',
        'phone': null,
      }).eq('id', userAId);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'sales.view', 'settings.view', 'team.view'},
      );

      UserSessionService.testSessionLoader = () => [
        UserSession(
          sessionId: 'sess-current-local',
          ipAddress: '127.0.0.1',
          userAgent: 'ThreadStock Desktop / Windows 11',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          updatedAt: DateTime.now(),
          isCurrentSession: true,
        ),
        UserSession(
          sessionId: 'sess-remote-device-1',
          ipAddress: '192.168.1.15',
          userAgent: 'ThreadStock POS Terminal #2',
          createdAt: DateTime.now().subtract(const Duration(days: 2)),
          updatedAt: DateTime.now().subtract(const Duration(hours: 3)),
          isCurrentSession: false,
        ),
      ];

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

      // -----------------------------------------------------------------------
      // SCENARIO 1: LIVE DATABASE CHECK CONSTRAINT VIOLATION (phone_e164_format)
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 1: Live Database Constraint Violation (23514) ---');
      // Direct database verification that check constraint is active
      bool directConstraintCaught = false;
      try {
        await client.from('profiles').update({'phone': 'invalid_phone'}).eq('id', userAId);
      } catch (e) {
        directConstraintCaught = true;
        debugPrint('[DB VERIFY] Direct update correctly rejected by PostgreSQL: $e');
        expect(e.toString(), contains('23514'));
      }
      expect(directConstraintCaught, isTrue, reason: 'Database phone_e164_format check constraint must be active');

      // Now inject controlled constraint failure into UI save operation
      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) async {
        throw const PostgrestException(
          message: 'new row for relation "profiles" violates check constraint "phone_e164_format"',
          code: '23514',
        );
      };

      await tester.enterText(firstNameField, 'ConstraintTest');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      // Verify UI shows RED error snackbar and NEVER green success
      expect(find.text('Profile details updated successfully.'), findsNothing);
      expect(find.textContaining('violates check constraint "phone_e164_format"'), findsOneWidget);

      await captureScreen(tester, '01_stage5_check_constraint_failure.png');
      debugPrint('✅ [PASS] Scenario 1: Check constraint violation truthfully reported; green success suppressed.');

      // Clear failure injection
      UserProfileService.testProfileUpdater = null;
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // SCENARIO 2: LIVE RLS AUTHORIZATION REJECTION (0 AFFECTED ROWS)
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 2: Live RLS Authorization Rejection (0 Affected Rows) ---');
      // Verify repository rejects zero affected rows via authoritative Postgrest check
      final repo = UserProfileRepository(client: client);
      bool rlsCaught = false;
      try {
        // User A attempts to update a non-existent or other user's profile ID
        await repo.updateProfile(
          userId: '00000000-0000-0000-0000-000000000000',
          firstName: 'Hacked',
          lastName: 'User',
        );
      } catch (e) {
        rlsCaught = true;
        debugPrint('[RLS VERIFY] Zero affected rows correctly raised exception: $e');
        expect(e.toString(), contains('PGRST116'));
      }
      expect(rlsCaught, isTrue, reason: 'Zero affected rows must trigger PGRST116 and reject false success');

      // Now inject RLS rejection into UI flow
      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) async {
        throw const PostgrestException(
          message: 'JSON object requested, multiple (or no) rows returned',
          code: 'PGRST116',
          details: 'The result contains 0 rows',
        );
      };

      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'RLSTest';
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('Profile details updated successfully.'), findsNothing);
      expect(find.textContaining('JSON object requested'), findsOneWidget);

      await captureScreen(tester, '02_stage5_rls_unauthorized_rejection.png');
      debugPrint('✅ [PASS] Scenario 2: RLS zero-affected-rows truthfully reported as failure.');

      UserProfileService.testProfileUpdater = null;
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // SCENARIO 3: PASSWORD REAUTHENTICATION FAILURE
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 3: Live Password Reauthentication Failure ---');
      final currPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // Enter WRONG current password
      await tester.enterText(currPassField, 'CompletelyWrongPass123!');
      await tester.enterText(newPassField, 'NewStrongSecret2026!#');
      await tester.enterText(confPassField, 'NewStrongSecret2026!#');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      // Wait for auth rejection
      bool reauthErrorFound = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Current password is incorrect. Please verify your credentials.').evaluate().isNotEmpty) {
          reauthErrorFound = true;
          break;
        }
      }
      expect(reauthErrorFound, isTrue, reason: 'Live backend must reject incorrect current password');
      expect(find.text('Password updated successfully.'), findsNothing);
      // Verify inputs are not cleared on failure
      expect(tester.widget<TextField>(currPassField).controller?.text, 'CompletelyWrongPass123!');

      await captureScreen(tester, '03_stage5_password_reauth_failure.png');
      debugPrint('✅ [PASS] Scenario 3: Password reauthentication failure correctly handled; credentials retained.');

      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // SCENARIO 4: PASSWORD UPDATE AUTH REJECTION (Same Password / Auth Policy)
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 4: Password Update Auth Policy Rejection ---');
      ProfilePage.testPasswordUpdater = (current, newPass) async {
        throw const AuthException(
          'New password should be different from the old password.',
          statusCode: '422',
        );
      };

      await tester.enterText(currPassField, defaultPassword);
      await tester.enterText(newPassField, defaultPassword);
      await tester.enterText(confPassField, defaultPassword);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('Password updated successfully.'), findsNothing);
      expect(find.textContaining('New password should be different from the old password.'), findsOneWidget);

      await captureScreen(tester, '04_stage5_password_auth_rejection.png');
      debugPrint('✅ [PASS] Scenario 4: Auth policy rejection displayed with truthful error snackbar.');

      ProfilePage.testPasswordUpdater = null;
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // SCENARIO 5: RAPID REPEATED CLICKS DEBOUNCING
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 5: Rapid Repeated Clicks Debouncing ---');
      int liveSaveCount = 0;
      final completer = Completer<UserProfile>();

      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) {
        liveSaveCount++;
        return completer.future;
      };

      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'DebounceLive';
      await tester.pumpAndSettle();

      // First click initiates save
      await tester.tap(find.text('Save Details'));
      await tester.pump(const Duration(milliseconds: 20));

      // Button is now displaying spinner and disabled
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);

      // Subsequent rapid clicks
      await tester.tap(spinner, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(spinner, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 20));

      expect(liveSaveCount, 1, reason: 'Duplicate in-flight clicks must be blocked');

      await captureScreen(tester, '05_stage5_rapid_clicks_debounced.png');

      completer.complete(
        const UserProfile(id: 'usr-live', firstName: 'DebounceLive', lastName: 'Pilot'),
      );
      await tester.pumpAndSettle();
      UserProfileService.testProfileUpdater = null;
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();
      debugPrint('✅ [PASS] Scenario 5: Rapid repeated clicks debounced cleanly.');

      // -----------------------------------------------------------------------
      // SCENARIO 6: BULK SESSION SIGN-OUT FAILURE
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 6: Bulk Session Sign-Out Interrupted/Rejected ---');
      ProfilePage.skipSignOutConfirmation = true;
      UserSessionService.testSignOutAllOtherSessions = () async {
        throw Exception('Network connection reset during session revocation');
      };

      final bulkSignOutBtn = find.text('Sign out of all other sessions');
      expect(bulkSignOutBtn, findsOneWidget);
      await tester.tap(bulkSignOutBtn);
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('Signed out of all other sessions.'), findsNothing);
      expect(find.text('Failed to sign out of other sessions.'), findsOneWidget);

      await captureScreen(tester, '06_stage5_bulk_signout_failure.png');
      debugPrint('✅ [PASS] Scenario 6: Bulk session sign-out failure accurately reported.');

      UserSessionService.testSignOutAllOtherSessions = null;
      ProfilePage.skipSignOutConfirmation = false;
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // SCENARIO 7: UNSAVED CHANGES DISCARD DIALOG
      // -----------------------------------------------------------------------
      debugPrint('\n--- SCENARIO 7: Unsaved Changes Discard Dialog ---');
      await tester.tap(firstNameField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(firstNameField).controller?.text = 'UnsavedDraft';
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);

      // Attempt navigation to trigger discard dialog
      final overviewTab = find.byKey(const ValueKey('nav_item_0'));
      await tester.tap(overviewTab);
      await tester.pumpAndSettle();

      expect(find.text('Discard unsaved profile changes?'), findsOneWidget);
      await captureScreen(tester, '07_stage5_discard_unsaved_dialog.png');

      // Click Discard Changes
      await tester.tap(find.text('Discard Changes'));
      await tester.pumpAndSettle();

      debugPrint('✅ [PASS] Scenario 7: Unsaved changes prompt protected discard correctly.');

      debugPrint('\n===========================================================');
      debugPrint('STAGE 5 NO FAKE SUCCESS: ALL LIVE WINDOWS SCENARIOS PASSED');
      debugPrint('===========================================================');
    },
  );
}
