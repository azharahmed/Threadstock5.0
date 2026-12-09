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
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userAEmail = 'owner@pilot.local';
  const userBEmail = 'cashier@pilot.local';
  const disposableEmail = 'disposable.profile.test@pilot.local';
  const defaultPassword = 'Test1234!';
  const updatedPassword = 'NewSecret2026!#';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage4_persistence/screenshots');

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
    'THREADSTOCK 5.0 — MY PROFILE STAGE 4 REAL PERSISTENCE ACCEPTANCE',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 4 REAL PERSISTENCE: LIVE BACKEND VERIFICATION');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // -----------------------------------------------------------------------
      // STEP 0: Supabase Client Initialization & Sanity Check
      // -----------------------------------------------------------------------
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[STEP 0] Connected to backend: ${AppEnvironment.supabaseUrl}');

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Reset test fixtures in the database
      final initialAuthA = await client.auth.signInWithPassword(
        email: userAEmail,
        password: defaultPassword,
      );
      final userAId = initialAuthA.user!.id;
      await client.from('profiles').update({
        'first_name': 'Owner',
        'last_name': 'Pilot',
        'full_name': 'Owner Pilot',
        'phone': null,
      }).eq('id', userAId);
      await client.auth.signOut();

      // Configure AuthorizationService for desktop shell rendering
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'sales.view', 'settings.view', 'team.view'},
      );

      // Configure multi-session mock for active sessions test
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

      // -----------------------------------------------------------------------
      // TASK 2: VERIFY NAME PERSISTENCE
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 2: Name Persistence Verification ---');
      final authA = await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: defaultPassword,
      );
      expect(authA.user, isNotNull);
      debugPrint('[AUTH] User A Authenticated: UID = $userAId');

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

      await captureScreen(tester, '01_stage4_initial_owner_profile.png');

      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      final lastNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter last name',
      );

      // Modify Name fields
      await tester.enterText(firstNameField, 'Helena-Stage4');
      await tester.enterText(lastNameField, 'Vance-Stage4');
      await tester.pumpAndSettle();

      expect(find.text('Unsaved changes'), findsOneWidget);

      // Save Details
      await tester.tap(find.text('Save Details'));
      await tester.pump();

      // Wait for success snackbar
      bool foundSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) {
          foundSuccess = true;
          break;
        }
      }
      expect(foundSuccess, isTrue, reason: 'Save Details snackbar must display');
      await tester.pumpAndSettle();

      // Independent raw query on public.profiles
      final dbRowName = await client
          .from('profiles')
          .select()
          .eq('id', userAId)
          .single();
      debugPrint('[DB VERIFY] public.profiles row: $dbRowName');
      expect(dbRowName['first_name'], 'Helena-Stage4');
      expect(dbRowName['last_name'], 'Vance-Stage4');
      expect(dbRowName['full_name'], 'Helena-Stage4 Vance-Stage4');

      // Verify navigation survival: Switch to Overview tab and back to Profile
      final navOverviewFinder = find.byKey(const ValueKey('nav_item_0'));
      expect(navOverviewFinder, findsOneWidget);
      await tester.tap(navOverviewFinder);
      await tester.pumpAndSettle();

      // Clear floating snackbars so bottom user menu is unobstructed
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // Open User menu to navigate back to My Profile
      final userMenuFinder = find.byTooltip('User menu');
      expect(userMenuFinder, findsOneWidget);
      await tester.tap(userMenuFinder, warnIfMissed: false);
      await tester.pumpAndSettle();

      final profileMenuItemFinder = find.text('My Profile');
      expect(profileMenuItemFinder, findsOneWidget);
      await tester.tap(profileMenuItemFinder);
      await tester.pumpAndSettle();

      // Assert persisted values survive navigation
      expect(tester.widget<TextField>(firstNameField).controller?.text, 'Helena-Stage4');
      expect(tester.widget<TextField>(lastNameField).controller?.text, 'Vance-Stage4');

      // Clear in-memory state and reload from DB
      await UserProfileService.instance.loadProfile(forceRefresh: true);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(firstNameField).controller?.text, 'Helena-Stage4');
      expect(tester.widget<TextField>(lastNameField).controller?.text, 'Vance-Stage4');

      // Verify avatar initials: "HV" from Helena-Stage4 Vance-Stage4
      expect(find.text('HV'), findsWidgets);

      await captureScreen(tester, '02_stage4_name_modified_persisted.png');
      debugPrint('✅ [PASS] Task 2: Name changes persist to database, survive navigation, and survive reload.');

      // -----------------------------------------------------------------------
      // TASK 3: VERIFY PHONE PERSISTENCE
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 3: Phone Persistence Verification ---');
      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );

      // 1. Valid phone update
      await tester.enterText(phoneField, '+15550199');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final dbRowPhone1 = await client.from('profiles').select().eq('id', userAId).single();
      debugPrint('[DB VERIFY] Phone after update: ${dbRowPhone1['phone']}');
      expect(dbRowPhone1['phone'], '+15550199');

      await captureScreen(tester, '03_stage4_valid_phone_persisted.png');
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Phone replacement
      await tester.tap(phoneField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = '+15550288';
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final dbRowPhone2 = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRowPhone2['phone'], '+15550288');
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // 3. Clearing phone to NULL
      await tester.tap(phoneField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = '';
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final dbRowPhoneNull = await client.from('profiles').select().eq('id', userAId).single();
      debugPrint('[DB VERIFY] Phone after clearing: ${dbRowPhoneNull['phone']}');
      expect(dbRowPhoneNull['phone'], isNull, reason: 'Phone must be NULL in public.profiles');
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // 4. Reload from backend: Ensure old Auth metadata does NOT revive a NULL phone
      await UserProfileService.instance.loadProfile(forceRefresh: true);
      await tester.pumpAndSettle();
      expect(UserProfileService.instance.currentProfile?.phone, isNull);
      expect(tester.widget<TextField>(phoneField).controller?.text, isEmpty);

      // 5. Invalid phone rejection: inline error and disabled button
      await tester.tap(phoneField);
      await tester.pumpAndSettle();
      tester.widget<TextField>(phoneField).controller?.text = 'not-a-valid-phone-12345';
      await tester.pumpAndSettle();
      expect(find.text('Invalid phone number format.'), findsOneWidget);

      final saveBtnContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final boxDeco = saveBtnContainer.decoration as BoxDecoration?;
      expect(boxDeco?.color, const Color(0xFF9CA3AF), reason: 'Save button must be disabled for invalid phone');

      // 6. Name and Phone modified together
      tester.widget<TextField>(firstNameField).controller?.text = 'Alexander';
      tester.widget<TextField>(lastNameField).controller?.text = 'McQueen';
      tester.widget<TextField>(phoneField).controller?.text = '+15550999';
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final dbRowCombined = await client.from('profiles').select().eq('id', userAId).single();
      expect(dbRowCombined['first_name'], 'Alexander');
      expect(dbRowCombined['last_name'], 'McQueen');
      expect(dbRowCombined['phone'], '+15550999');

      await captureScreen(tester, '04_stage4_phone_cleared_to_null.png');
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();
      debugPrint('✅ [PASS] Task 3: Phone updates, replacements, clearing to NULL, and combined edits strictly verified.');

      // -----------------------------------------------------------------------
      // TASK 4: VERIFY PASSWORD PERSISTENCE (DISPOSABLE ACCOUNT)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Password Persistence Verification ---');
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      final authDisp = await AuthService.instance.signInWithPassword(
        email: disposableEmail,
        password: defaultPassword,
      );
      expect(authDisp.user, isNotNull);
      final dispUserId = authDisp.user!.id;
      debugPrint('[AUTH] Disposable User Signed in: UID = $dispUserId');

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final currentPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confirmPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      tester.widget<TextField>(currentPassField).controller?.text = defaultPassword;
      tester.widget<TextField>(newPassField).controller?.text = updatedPassword;
      tester.widget<TextField>(confirmPassField).controller?.text = updatedPassword;
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pump();

      bool foundPassSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Password updated successfully.').evaluate().isNotEmpty) {
          foundPassSuccess = true;
          break;
        }
      }
      expect(foundPassSuccess, isTrue, reason: 'Password update snackbar must appear');
      await tester.pumpAndSettle();

      // Verify form inputs were cleared
      expect(tester.widget<TextField>(currentPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confirmPassField).controller?.text, isEmpty);

      await captureScreen(tester, '05_stage4_password_update_success.png');
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // Sign out and verify credential changes on backend
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      // 1. Confirm OLD credentials are REJECTED
      bool oldCredentialsRejected = false;
      try {
        await client.auth.signInWithPassword(
          email: disposableEmail,
          password: defaultPassword,
        );
      } catch (e) {
        oldCredentialsRejected = true;
        debugPrint('[AUTH EXPECTED REJECTION] Old password rejected: $e');
      }
      expect(oldCredentialsRejected, isTrue, reason: 'Old password must be rejected after update');

      // 2. Confirm NEW credentials WORK
      final freshNewAuth = await client.auth.signInWithPassword(
        email: disposableEmail,
        password: updatedPassword,
      );
      expect(freshNewAuth.user, isNotNull);
      expect(freshNewAuth.session, isNotNull);
      debugPrint('[AUTH SUCCESS] Authenticated successfully with NEW password');

      // 3. Restore disposable password back to defaultPassword for idempotency
      await client.auth.updateUser(UserAttributes(password: defaultPassword));
      await client.auth.signOut();
      debugPrint('✅ [PASS] Task 4: Password update persisted, old credentials rejected, new credentials verified.');

      // -----------------------------------------------------------------------
      // TASK 5: VERIFY SESSION STATE & MULTI-USER ISOLATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 5: Session State & Multi-User Isolation ---');

      // 1. Confirm logout clears local authenticated state
      expect(AuthService.instance.isAuthenticated, isFalse);
      expect(AuthService.instance.currentUser, isNull);

      // 2. Sign in as User B (cashier@pilot.local)
      final authB = await AuthService.instance.signInWithPassword(
        email: userBEmail,
        password: defaultPassword,
      );
      expect(authB.user, isNotNull);
      debugPrint('[AUTH] User B Signed in: ${authB.user!.id} (${authB.user!.email})');

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify User B profile renders cashier@pilot.local and NEVER User A's data
      expect(find.text(userBEmail), findsWidgets);
      expect(find.text(userAEmail), findsNothing);
      expect(find.text('Alexander'), findsNothing);
      expect(find.text('McQueen'), findsNothing);

      await captureScreen(tester, '06_stage4_user_b_isolation_profile.png');

      // 3. Active sessions: verify individual remote revocation is honestly disabled
      expect(find.text('Sign out (Unavailable)'), findsOneWidget);

      // 4. Bulk sign-out dialog
      await tester.tap(find.text('Sign out of all other sessions'));
      await tester.pumpAndSettle();

      expect(find.text('Sign out of all other sessions?'), findsOneWidget);
      await captureScreen(tester, '07_stage4_session_bulk_signout_dialog.png');

      await tester.tap(find.text('Sign Out Others'));
      await tester.pump();

      bool foundBulkSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        if (find.text('Signed out of all other sessions.').evaluate().isNotEmpty) {
          foundBulkSuccess = true;
          break;
        }
      }
      expect(foundBulkSuccess, isTrue);
      ScaffoldMessenger.of(rootKey.currentContext!).clearSnackBars();
      await tester.pumpAndSettle();

      // Confirm User B's current session remains valid
      expect(AuthService.instance.isAuthenticated, isTrue);
      debugPrint('✅ [PASS] Task 5: Logout clearing, multi-user isolation, and bulk session protection verified.');

      // -----------------------------------------------------------------------
      // TASK 6: VERIFY FAILED AND PARTIAL WRITES
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Failed and Partial Writes Verification ---');

      // 1. Cross-tenant / RLS violation: User B attempts to mutate User A's profile row
      bool rlsBlocked = false;
      try {
        final res = await client
            .from('profiles')
            .update({'first_name': 'Hacked-By-UserB'})
            .eq('id', userAId)
            .select()
            .maybeSingle();
        if (res == null) {
          // RLS update policy `(id = auth.uid())` filtered out the row
          rlsBlocked = true;
        }
      } catch (e) {
        rlsBlocked = true;
        debugPrint('[RLS REJECTION VERIFIED] Mutation rejected: $e');
      }
      expect(rlsBlocked, isTrue, reason: 'RLS must reject cross-user profile mutations');

      // Confirm User B cannot select User A's row due to RLS select policy
      final unauthorizedSelect = await client.from('profiles').select().eq('id', userAId).maybeSingle();
      expect(unauthorizedSelect, isNull, reason: 'RLS select policy must prevent reading another user profile');

      // 2. Schema check constraint rejection on invalid phone
      bool constraintRejected = false;
      try {
        await client
            .from('profiles')
            .update({'phone': 'invalid-not-e164'})
            .eq('id', authB.user!.id)
            .select()
            .single();
      } catch (e) {
        constraintRejected = true;
        debugPrint('[CHECK CONSTRAINT VERIFIED] Invalid phone rejected: $e');
      }
      expect(constraintRejected, isTrue, reason: 'Database check constraint must reject invalid phone');

      // -----------------------------------------------------------------------
      // FINAL CONSISTENCY CHECK: RE-LOGIN AS USER A
      // -----------------------------------------------------------------------
      debugPrint('\n--- FINAL: Re-Login as User A & Verify Exact Persistence ---');
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: defaultPassword,
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final checkUserA = await client.from('profiles').select().eq('id', userAId).single();
      debugPrint('[FINAL DB VERIFY] User A row after re-login: $checkUserA');
      expect(checkUserA['first_name'], 'Alexander');
      expect(checkUserA['last_name'], 'McQueen');
      expect(checkUserA['phone'], '+15550999');

      expect(tester.widget<TextField>(firstNameField).controller?.text, 'Alexander');
      expect(tester.widget<TextField>(lastNameField).controller?.text, 'McQueen');
      expect(tester.widget<TextField>(phoneField).controller?.text, '+15550999');

      await captureScreen(tester, '08_stage4_relogin_persisted_verified.png');
      debugPrint('✅ [PASS] Final: Re-login verified complete persistence of all profile fields.');

      debugPrint('\n===========================================================');
      debugPrint('STAGE 4 REAL PERSISTENCE ACCEPTANCE: ALL TASKS PASS');
      debugPrint('===========================================================');
    },
  );
}
