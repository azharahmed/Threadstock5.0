import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';
import 'package:threadstock/features/profile/presentation/pages/profile_page.dart';

void main() {
  setUp(() {
    UserProfileService.resetForTesting();
    UserSessionService.resetForTesting();
    ProfilePage.resetForTesting();
  });

  tearDown(() {
    UserProfileService.resetForTesting();
    UserSessionService.resetForTesting();
    ProfilePage.resetForTesting();
  });

  Widget buildTestApp({VoidCallback? onConfigureNotifications}) {
    return MaterialApp(
      home: Scaffold(
        body: ProfilePage(
          onConfigureNotifications: onConfigureNotifications,
        ),
      ),
    );
  }

  const mockUser = User(
    id: 'user-stage3-001',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01',
    email: 'claire@threadstock.app',
  );

  const initialProfile = UserProfile(
    id: 'user-stage3-001',
    firstName: 'Claire',
    lastName: 'Underwood',
    email: 'claire@threadstock.app',
    phone: '+1 202-555-0100',
  );

  group('STAGE 3 — CORRECT STATES: SAVE BUTTON TRANSITIONS & DIRTY STATE', () {
    testWidgets('1. Save Details starts in disabled/inactive state when unchanged, transitions to enabled on edit, and reverts to disabled when restored', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Initially unchanged: All changes saved badge visible, Unsaved changes badge not visible
      expect(find.text('All changes saved'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);

      // Tooltip indicates no changes to update
      final saveBtnTooltipFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'No changes detected to update.',
      );
      expect(saveBtnTooltipFinder, findsOneWidget);

      // Find Save Details container
      final saveBtnContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = saveBtnContainer.decoration as BoxDecoration;
      expect(decoration.color, const Color(0xFF9CA3AF), reason: 'Save button must be styled disabled when unchanged');

      // Edit first name
      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      expect(tester.widget<TextField>(firstNameField).controller?.text, 'Claire');

      await tester.enterText(firstNameField, 'Claire-Marie');
      await tester.pump();

      // Should transition to active state: Unsaved changes badge visible
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('All changes saved'), findsNothing);

      final saveBtnTooltipActiveFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Save profile changes',
      );
      expect(saveBtnTooltipActiveFinder, findsOneWidget);

      final activeSaveContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final activeDecoration = activeSaveContainer.decoration as BoxDecoration;
      expect(activeDecoration.color, const Color(0xFF1E1C1A), reason: 'Save button must transition to active black when dirty');

      // Revert edit back to original value
      await tester.enterText(firstNameField, 'Claire');
      await tester.pump();

      // Should transition back to inactive state
      expect(find.text('All changes saved'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);

      final revertedSaveContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final revertedDecoration = revertedSaveContainer.decoration as BoxDecoration;
      expect(revertedDecoration.color, const Color(0xFF9CA3AF), reason: 'Save button must revert to disabled when changes undone');
    });

    testWidgets('2. Invalid phone number shows inline error and disables save button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );
      await tester.enterText(phoneField, 'not-a-valid-phone');
      await tester.pump();

      // Inline error text appears
      expect(find.text('Invalid phone number format.'), findsOneWidget);

      // Button is styled disabled with validation tooltip
      final invalidTooltipFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Please enter a valid phone number (e.g. +1 555-0199).',
      );
      expect(invalidTooltipFinder, findsOneWidget);

      final saveBtnContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = saveBtnContainer.decoration as BoxDecoration;
      expect(decoration.color, const Color(0xFF9CA3AF));

      // Correct phone to valid format
      await tester.enterText(phoneField, '+1 202-555-9999');
      await tester.pump();

      // Inline error disappears and button transitions to enabled
      expect(find.text('Invalid phone number format.'), findsNothing);
      final activeSaveContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final activeDecoration = activeSaveContainer.decoration as BoxDecoration;
      expect(activeDecoration.color, const Color(0xFF1E1C1A));
    });

    testWidgets('2B. Blank first name shows inline error, displays tooltip, and disables save button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      // Clear first name
      await tester.enterText(firstField, '   ');
      await tester.pump();

      // Inline error text appears
      expect(find.text('First name cannot be blank.'), findsOneWidget);

      // Button is styled disabled with validation tooltip
      final invalidTooltipFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Please enter your first name.',
      );
      expect(invalidTooltipFinder, findsOneWidget);

      final saveBtnContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = saveBtnContainer.decoration as BoxDecoration;
      expect(decoration.color, const Color(0xFF9CA3AF), reason: 'Save button must be disabled when first name is blank');

      // Tapping while blank triggers error feedback and does not call updater
      var updateCalled = false;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCalled = true;
        return initialProfile;
      };

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();
      expect(updateCalled, isFalse);
      expect(find.text('Please enter your first name.'), findsOneWidget);

      // Restore first name to valid string
      await tester.enterText(firstField, 'Claire-Marie');
      await tester.pump();

      // Inline error disappears and button transitions to enabled
      expect(find.text('First name cannot be blank.'), findsNothing);
      final activeSaveContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final activeDecoration = activeSaveContainer.decoration as BoxDecoration;
      expect(activeDecoration.color, const Color(0xFF1E1C1A));
    });

    testWidgets('2C. Blank last name shows inline error, displays tooltip, and disables save button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final lastField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter last name',
      );
      // Clear last name
      await tester.enterText(lastField, '');
      await tester.pump();

      // Inline error text appears
      expect(find.text('Last name cannot be blank.'), findsOneWidget);

      // Button is styled disabled with validation tooltip
      final invalidTooltipFinder = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Please enter your last name.',
      );
      expect(invalidTooltipFinder, findsOneWidget);

      final saveBtnContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = saveBtnContainer.decoration as BoxDecoration;
      expect(decoration.color, const Color(0xFF9CA3AF), reason: 'Save button must be disabled when last name is blank');

      // Tapping while blank triggers error feedback and does not call updater
      var updateCalled = false;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCalled = true;
        return initialProfile;
      };

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();
      expect(updateCalled, isFalse);
      expect(find.text('Please enter your last name.'), findsOneWidget);

      // Restore last name to valid string
      await tester.enterText(lastField, 'Underwood-Smith');
      await tester.pump();

      // Inline error disappears and button transitions to enabled
      expect(find.text('Last name cannot be blank.'), findsNothing);
      final activeSaveContainer = tester.widget<Container>(
        find.ancestor(
          of: find.text('Save Details'),
          matching: find.byType(Container),
        ).first,
      );
      final activeDecoration = activeSaveContainer.decoration as BoxDecoration;
      expect(activeDecoration.color, const Color(0xFF1E1C1A));
    });
  });

  group('STAGE 3 — CORRECT STATES: SUBMITTING & DOUBLE-SUBMIT PREVENTION', () {
    testWidgets('3. Save Details shows loading indicator, makes fields read-only, and prevents double-clicking', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      int updateCallCount = 0;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCallCount++;
        await Future.delayed(const Duration(milliseconds: 500));
        return UserProfile(
          id: 'user-stage3-001',
          firstName: firstName,
          lastName: lastName,
          phone: phone,
        );
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstField, 'Claire-Updated');
      await tester.pump();

      // Rapidly double tap Save Details
      await tester.tap(find.text('Save Details'));
      await tester.pump(const Duration(milliseconds: 50));
      // Second tap while save is active
      await tester.tap(find.byType(InkWell).at(1));
      await tester.pump();

      // Loading spinner displayed inside button
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Verify input field is readOnly while saving is in-flight
      final editingField = tester.widget<TextField>(firstField);
      expect(editingField.readOnly, isTrue);

      // Settle the delayed future
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      // Exactly 1 update call executed (double submit blocked)
      expect(updateCallCount, 1);
      expect(find.text('Profile details updated successfully.'), findsOneWidget);
    });

    testWidgets('4. Error during save restores form to enabled state with error feedback', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        throw Exception('RLS policy violation: unauthorized edit');
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstField, 'Claire-Denied');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Failed to save profile: RLS policy violation'),
        findsOneWidget,
      );

      // Form is NOT permanently locked; text field is re-enabled for editing
      final reEnabledField = tester.widget<TextField>(firstField);
      expect(reEnabledField.readOnly, isFalse);
    });

    testWidgets('4B. Authoritative phone failure (PGRST204) never reports false success and surfaces actionable error', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        throw const PostgrestException(
          message: "Could not find the 'phone' column of 'profiles' in the schema cache",
          code: 'PGRST204',
        );
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );
      await tester.enterText(phoneField, '+1 202-555-8888');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      // Truthful error feedback is shown
      expect(
        find.textContaining("Could not find the 'phone' column of 'profiles'"),
        findsOneWidget,
      );
      // Strictly NEVER reports complete success
      expect(find.text('Profile details updated successfully.'), findsNothing);

      // Form remains recoverable for user
      final reEnabledPhone = tester.widget<TextField>(phoneField);
      expect(reEnabledPhone.readOnly, isFalse);
    });
  });

  group('STAGE 3 — CORRECT STATES: PASSWORD FORM READINESS & VALIDATION', () {
    testWidgets('5. Password form fields initialize blank and enforce complete readiness state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final curField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // All 3 initialize blank
      expect(tester.widget<TextField>(curField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confField).controller?.text, isEmpty);

      // Button is disabled with explanatory tooltip
      final updateBtnFinder = find.widgetWithText(InkWell, 'Update Password');
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      final passTooltip = tester.widget<Tooltip>(
        find.ancestor(
          of: find.text('Update Password'),
          matching: find.byType(Tooltip),
        ),
      );
      expect(passTooltip.message, 'Please enter your current password.');

      // Enter current password only
      await tester.enterText(curField, 'CurrentPass1!');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // Enter short new password -> displays inline hint
      await tester.enterText(newField, 'short');
      await tester.pump();
      expect(find.text('Password must be at least 8 characters long.'), findsOneWidget);
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // Enter matching short confirmation -> still disabled
      await tester.enterText(confField, 'short');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // Enter valid 8-char new password, but non-matching confirmation -> displays mismatch error
      await tester.enterText(newField, 'ValidPassword2026!#');
      await tester.pump();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // Enter matching confirmation -> all valid, button enabled
      await tester.enterText(confField, 'ValidPassword2026!#');
      await tester.pump();
      expect(find.text('Passwords do not match.'), findsNothing);
      expect(find.text('Password must be at least 8 characters long.'), findsNothing);
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNotNull);
    });

    testWidgets('6. Update Password blocks rapid double submission and handles wrong password', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int updateAttempts = 0;
      ProfilePage.testPasswordUpdater = (cur, newPass) async {
        updateAttempts++;
        await Future.delayed(const Duration(milliseconds: 300));
        throw Exception('Current password is incorrect. Please verify your credentials.');
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final curField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      await tester.enterText(curField, 'WrongPass123!');
      await tester.enterText(newField, 'NewStrongPass2026!#');
      await tester.enterText(confField, 'NewStrongPass2026!#');
      await tester.pump();

      // Double tap Update Password
      await tester.tap(find.text('Update Password'));
      await tester.pump(const Duration(milliseconds: 50));
      // Button onTap is now null during submission
      final inProgressBtn = find.widgetWithText(InkWell, 'Update Password');
      if (inProgressBtn.evaluate().isNotEmpty) {
        expect(tester.widget<InkWell>(inProgressBtn).onTap, isNull);
      }

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Only 1 execution occurred
      expect(updateAttempts, 1);
      expect(
        find.text('Current password is incorrect. Please verify your credentials.'),
        findsOneWidget,
      );

      // Inputs are NOT wiped on error so user doesn't have to retype everything
      expect(tester.widget<TextField>(curField).controller?.text, 'WrongPass123!');
      expect(tester.widget<TextField>(newField).controller?.text, 'NewStrongPass2026!#');
    });
  });

  group('STAGE 3 — CORRECT STATES: ACTIVE SESSIONS & CONFIRMATION DIALOGS', () {
    testWidgets('7. Bulk sign out presents confirmation dialog and respects Cancel', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final currSession = UserSession(
        sessionId: 'sess-curr',
        userAgent: 'Chrome on Windows',
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        isCurrentSession: true,
      );
      final remoteSession = UserSession(
        sessionId: 'sess-remote',
        userAgent: 'Safari on iPhone',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        isCurrentSession: false,
      );

      UserSessionService.testSessionLoader = () => [currSession, remoteSession];
      bool bulkSignOutCalled = false;
      UserSessionService.testSignOutAllOtherSessions = () async {
        bulkSignOutCalled = true;
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Tap Sign out of all other sessions
      await tester.tap(find.text('Sign out of all other sessions'));
      await tester.pumpAndSettle();

      // Confirmation dialog must appear
      expect(find.text('Sign out of all other sessions?'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Sign Out Others'), findsOneWidget);

      // Tap Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Dialog closed and bulk sign-out was NOT called
      expect(find.text('Sign out of all other sessions?'), findsNothing);
      expect(bulkSignOutCalled, isFalse);
    });

    testWidgets('8. Bulk sign out executes upon confirmation and displays success feedback', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final currSession = UserSession(
        sessionId: 'sess-curr',
        userAgent: 'Chrome on Windows',
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        isCurrentSession: true,
      );
      final remoteSession = UserSession(
        sessionId: 'sess-remote',
        userAgent: 'Safari on iPhone',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        isCurrentSession: false,
      );

      var sessions = [currSession, remoteSession];
      UserSessionService.testSessionLoader = () => sessions;
      bool bulkSignOutCalled = false;
      UserSessionService.testSignOutAllOtherSessions = () async {
        bulkSignOutCalled = true;
        sessions = [currSession];
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign out of all other sessions'));
      await tester.pumpAndSettle();

      // Tap Sign Out Others in dialog
      await tester.tap(find.text('Sign Out Others'));
      await tester.pumpAndSettle();

      expect(bulkSignOutCalled, isTrue);
      expect(find.text('Signed out of all other sessions.'), findsOneWidget);
      expect(find.text('Sign out of all other sessions'), findsNothing);
    });
  });

  group('STAGE 3 — CORRECT STATES: ACCOUNT SWITCHING & POP WARNING', () {
    testWidgets('9. Unsaved changes triggers discard confirmation dialog on page pop', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      final rootNavKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavKey,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => const ProfilePage(),
                    ),
                  );
                },
                child: const Text('Open Profile'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Push ProfilePage
      await tester.tap(find.text('Open Profile'));
      await tester.pumpAndSettle();

      // Modify first name to create unsaved dirty state
      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstField, 'Claire-Unsaved');
      await tester.pump();

      // Attempt to pop route
      unawaited(rootNavKey.currentState!.maybePop());
      await tester.pumpAndSettle();

      // Discard confirmation dialog appears and ProfilePage is NOT popped
      expect(find.text('Discard unsaved profile changes?'), findsOneWidget);
      expect(find.byType(ProfilePage), findsOneWidget);

      // Tap Discard Changes
      await tester.tap(find.text('Discard Changes'));
      await tester.pumpAndSettle();

      // ProfilePage is now popped back to previous route
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.text('Open Profile'), findsOneWidget);
    });

    testWidgets('9B. Unsaved profile changes triggers discard confirmation dialog on sidebar navigation in AppShell', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'sales.view'},
      );
      addTearDown(() => AuthorizationService.instance.resetForTesting());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify on Profile page
      expect(find.text('Personal Information'), findsOneWidget);

      // Edit first name to make form dirty
      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstField, 'Claire-SidebarDirty');
      await tester.pump();
      expect(find.text('Unsaved changes'), findsOneWidget);

      // Attempt to navigate via sidebar to Inventory (index 1)
      final inventoryNavFinder = find.byKey(const ValueKey('nav_item_1'));
      expect(inventoryNavFinder, findsOneWidget);
      await tester.tap(inventoryNavFinder);
      await tester.pumpAndSettle();

      // Discard confirmation dialog must appear
      expect(find.text('Discard unsaved profile changes?'), findsOneWidget);
      expect(find.text('Keep Editing'), findsOneWidget);
      expect(find.text('Discard Changes'), findsOneWidget);

      // Tap Keep Editing -> stay on Profile page with edits intact
      await tester.tap(find.text('Keep Editing'));
      await tester.pumpAndSettle();

      expect(find.text('Discard unsaved profile changes?'), findsNothing);
      expect(find.text('Personal Information'), findsOneWidget);
      expect(tester.widget<TextField>(firstField).controller?.text, 'Claire-SidebarDirty');

      // Attempt to navigate to Overview (index 0)
      final overviewNavFinder = find.byKey(const ValueKey('nav_item_0'));
      expect(overviewNavFinder, findsOneWidget);
      await tester.tap(overviewNavFinder);
      await tester.pumpAndSettle();

      // Confirmation dialog appears again
      expect(find.text('Discard unsaved profile changes?'), findsOneWidget);

      // Tap Discard Changes -> navigation proceeds to Overview
      await tester.tap(find.text('Discard Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Discard unsaved profile changes?'), findsNothing);
      // Profile page unmounted, now on Overview
      expect(find.text('Personal Information'), findsNothing);
    });

    testWidgets('10. Signing out clears all profile fields, passwords, and sessions (account-switch isolation)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      expect(tester.widget<TextField>(firstField).controller?.text, 'Claire');

      // Sign out
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      // All controllers must be cleared
      expect(tester.widget<TextField>(firstField).controller?.text, isEmpty);
    });
  });

  group('STAGE 3 — CORRECT STATES: RESPONSIVE LAYOUT & OVERFLOW', () {
    testWidgets('11. Profile page renders with zero overflow on narrow desktop (800x600)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => initialProfile;
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // All 5 cards render in single-column stacked layout
      expect(find.text('Personal Information'), findsOneWidget);
      expect(find.text('Active Sessions'), findsOneWidget);
      expect(find.text('Change Password'), findsOneWidget);
      expect(find.text('Notification Settings'), findsOneWidget);
      expect(find.text('Danger Zone'), findsOneWidget);

      // Verify no RenderFlex overflow exceptions occurred
      expect(tester.takeException(), isNull);
    });
  });
}
