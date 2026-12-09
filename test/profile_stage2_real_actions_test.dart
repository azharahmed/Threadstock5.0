import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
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

  Widget buildTestApp() {
    return const MaterialApp(
      home: Scaffold(
        body: ProfilePage(),
      ),
    );
  }

  group('STAGE 2 — REAL ACTIONS: SAVE DETAILS', () {
    testWidgets('1. Save Details successfully updates profile with feedback', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-001',
        firstName: 'Claire',
        lastName: 'Underwood',
        email: 'claire@threadstock.app',
        phone: '+1 202-555-0100',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      var updateCalled = false;
      String? savedFirst, savedLast, savedPhone;

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCalled = true;
        savedFirst = firstName;
        savedLast = lastName;
        savedPhone = phone;
        return UserProfile(
          id: 'user-001',
          firstName: firstName,
          lastName: lastName,
          fullName: '$firstName $lastName',
          email: 'claire@threadstock.app',
          phone: phone,
        );
      };

      const mockUser = User(
        id: 'user-001',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'claire@threadstock.app',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Modify first name and phone
      final firstNameField = find.widgetWithText(TextField, 'Claire');
      final phoneField = find.widgetWithText(TextField, '+1 202-555-0100');

      await tester.enterText(firstNameField, 'Claire-Marie');
      await tester.enterText(phoneField, '+1 202-555-9999');
      await tester.pump();

      // Tap Save Details
      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(updateCalled, isTrue);
      expect(savedFirst, 'Claire-Marie');
      expect(savedLast, 'Underwood');
      expect(savedPhone, '+1 202-555-9999');
      expect(
        find.text('Profile details updated successfully.'),
        findsOneWidget,
      );
    });

    testWidgets('2. Save Details rejects unchanged update with info snackbar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-002',
        firstName: 'Frank',
        lastName: 'Underwood',
        email: 'frank@threadstock.app',
        phone: '+1 202-555-0101',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      var updateCalled = false;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCalled = true;
        return initialProfile;
      };

      const mockUser = User(
        id: 'user-002',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'frank@threadstock.app',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Tap Save Details without modifying anything
      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(updateCalled, isFalse);
      expect(find.text('No changes detected to update.'), findsOneWidget);
      expect(find.text('Profile details updated successfully.'), findsNothing);
    });

    testWidgets('3. Save Details displays error snackbar when backend fails', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-003',
        firstName: 'Doug',
        lastName: 'Stamper',
        email: 'doug@threadstock.app',
        phone: '+1 202-555-0102',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        throw Exception('Database error: column mismatch or RLS denied');
      };

      const mockUser = User(
        id: 'user-003',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'doug@threadstock.app',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.widgetWithText(TextField, 'Doug');
      await tester.enterText(firstField, 'Douglas');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Failed to save profile: Database error'),
        findsOneWidget,
      );
      expect(find.text('Profile details updated successfully.'), findsNothing);
    });

    testWidgets('4. Save Details enforces signed-in user requirement', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileLoader = () => const UserProfile(
        id: 'unauth-1',
        firstName: 'Guest',
      );

      // Ensure user is signed out
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final firstField = find.widgetWithText(TextField, 'Guest');
      await tester.enterText(firstField, 'Guest-Modified');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(
        find.text('You must be signed in to update your profile.'),
        findsOneWidget,
      );
    });

    testWidgets('4B. Save Details rejects invalid phone format without calling backend', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-phone-invalid',
        firstName: 'Jane',
        lastName: 'Doe',
        phone: '+1 555-0100',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      var updaterCalled = false;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updaterCalled = true;
        return initialProfile;
      };

      const mockUser = User(
        id: 'user-phone-invalid',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'jane@threadstock.app',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );

      // Test 1: Letters in phone
      await tester.enterText(phoneField, 'not-a-phone-number');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(updaterCalled, isFalse);
      expect(
        find.text('Please enter a valid phone number (e.g. +1 555-0199).'),
        findsOneWidget,
      );

      // Test 2: Too short / invalid symbols
      await tester.enterText(phoneField, '123#');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(updaterCalled, isFalse);
      expect(
        find.text('Please enter a valid phone number (e.g. +1 555-0199).'),
        findsOneWidget,
      );
    });

    testWidgets('4C. Authoritative phone persists and survives refresh and relogin', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Production-shaped authoritative storage simulation
      Map<String, dynamic> dbProfile = {
        'id': 'user-auth-phone',
        'first_name': 'Alexander',
        'last_name': 'McQueen',
        'email': 'alex@couture.com',
        'phone': '+44 20 7123 4567',
      };

      UserProfileService.testProfileLoader = () =>
          UserProfile.fromMap(Map<String, dynamic>.from(dbProfile));

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        dbProfile['first_name'] = firstName;
        dbProfile['last_name'] = lastName;
        dbProfile['phone'] = phone.isEmpty ? null : phone;
        return UserProfile.fromMap(Map<String, dynamic>.from(dbProfile));
      };

      const mockUser = User(
        id: 'user-auth-phone',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'alex@couture.com',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('+44 20 7123 4567'), findsOneWidget);

      // Mutate phone to new valid number
      final phoneField = find.widgetWithText(TextField, '+44 20 7123 4567');
      await tester.enterText(phoneField, '+44 20 7999 8888');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(
        find.text('Profile details updated successfully.'),
        findsOneWidget,
      );
      expect(dbProfile['phone'], '+44 20 7999 8888');

      // Refresh verification: clear in-memory state and reload from DB
      UserProfileService.instance.clear();
      final reloaded = await UserProfileService.instance.loadProfile();
      expect(reloaded?.phone, '+44 20 7999 8888');

      // Logout and new login verification:
      await AuthService.instance.signOut();
      expect(UserProfileService.instance.currentProfile, isNull);

      AuthService.instance.setAuthenticatedForTesting(user: mockUser);
      final loggedInProfile = await UserProfileService.instance.loadProfile();
      expect(loggedInProfile?.phone, '+44 20 7999 8888');
    });

    testWidgets('4D. Blanking out phone sets null in profiles and does not revive old Auth phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      Map<String, dynamic> dbProfile = {
        'id': 'user-blank-phone',
        'first_name': 'Coco',
        'last_name': 'Chanel',
        'email': 'coco@paris.fr',
        'phone': '+33 1 40 00 11 22',
      };

      // Even if auth user metadata still had an old phone
      const mockUser = User(
        id: 'user-blank-phone',
        appMetadata: {},
        userMetadata: {'phone': '+33 1 40 00 11 22'},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'coco@paris.fr',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      UserProfileService.testProfileLoader = () => UserProfile.fromMap(
            Map<String, dynamic>.from(dbProfile),
            authPhone: '+33 1 40 00 11 22',
          );

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        dbProfile['phone'] = phone.isEmpty ? null : phone;
        return UserProfile.fromMap(
          Map<String, dynamic>.from(dbProfile),
          authPhone: '+33 1 40 00 11 22',
        );
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('+33 1 40 00 11 22'), findsOneWidget);

      // Clear the phone field completely (blank input)
      final phoneField = find.widgetWithText(TextField, '+33 1 40 00 11 22');
      await tester.enterText(phoneField, '');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(
        find.text('Profile details updated successfully.'),
        findsOneWidget,
      );
      // Authoritative database row must now be null
      expect(dbProfile['phone'], isNull);

      // On reload, it must NOT revive '+33 1 40 00 11 22'
      UserProfileService.instance.clear();
      final reloaded = await UserProfileService.instance.loadProfile();
      expect(reloaded?.phone, isNull);
    });
  });

  group('STAGE 2 — REAL ACTIONS: UPDATE PASSWORD', () {
    testWidgets('5. Update Password enforces form validation rules', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Find password textfields by hint texts
      final curField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // 1. Initially empty: button disabled
      final updateBtnFinder = find.widgetWithText(InkWell, 'Update Password');
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // 2. Short new password (< 8 chars): button still disabled
      await tester.enterText(curField, 'CurrentPass123!');
      await tester.enterText(newField, 'Short1!');
      await tester.enterText(confField, 'Short1!');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // 3. Mismatched passwords: button still disabled
      await tester.enterText(newField, 'ValidPass2026!#');
      await tester.enterText(confField, 'MismatchPass2026!#');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // 4. Missing current password: button still disabled
      await tester.enterText(curField, '');
      await tester.enterText(newField, 'ValidPass2026!#');
      await tester.enterText(confField, 'ValidPass2026!#');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNull);

      // 5. All valid: button enabled
      await tester.enterText(curField, 'CurrentPass123!');
      await tester.pump();
      expect(tester.widget<InkWell>(updateBtnFinder).onTap, isNotNull);
    });

    testWidgets('6. Update Password executes real updater and clears inputs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var updaterCalled = false;
      String? submittedCurrent, submittedNew;

      ProfilePage.testPasswordUpdater = (current, newPass) async {
        updaterCalled = true;
        submittedCurrent = current;
        submittedNew = newPass;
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

      await tester.enterText(curField, 'OldSecurePass1!');
      await tester.enterText(newField, 'BrandNewPass2026!#');
      await tester.enterText(confField, 'BrandNewPass2026!#');
      await tester.pump();

      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();

      expect(updaterCalled, isTrue);
      expect(submittedCurrent, 'OldSecurePass1!');
      expect(submittedNew, 'BrandNewPass2026!#');
      expect(find.text('Password updated successfully.'), findsOneWidget);

      // Inputs must be cleared
      expect(tester.widget<TextField>(curField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confField).controller?.text, isEmpty);
    });

    testWidgets('7. Update Password handles wrong current password failure', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ProfilePage.testPasswordUpdater = (current, newPass) async {
        throw Exception(
          'Current password is incorrect. Please verify your credentials.',
        );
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

      await tester.enterText(curField, 'WrongOldPass1!');
      await tester.enterText(newField, 'BrandNewPass2026!#');
      await tester.enterText(confField, 'BrandNewPass2026!#');
      await tester.pump();

      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();

      expect(
        find.text('Current password is incorrect. Please verify your credentials.'),
        findsOneWidget,
      );
      expect(find.text('Password updated successfully.'), findsNothing);
    });
  });

  group('STAGE 2 — REAL ACTIONS: PASSWORD VISIBILITY TOGGLES', () {
    testWidgets('8. Visibility toggles independently toggle obscureText', (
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

      // Initially all 3 are obscured
      expect(tester.widget<TextField>(curField).obscureText, isTrue);
      expect(tester.widget<TextField>(newField).obscureText, isTrue);
      expect(tester.widget<TextField>(confField).obscureText, isTrue);

      // Find the toggle buttons (suffixIcon in TextField decoration)
      final iconButtons = find.byType(IconButton);
      expect(iconButtons, findsNWidgets(3));

      // Toggle Current Password
      await tester.tap(iconButtons.at(0));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(curField).obscureText, isFalse);
      expect(tester.widget<TextField>(newField).obscureText, isTrue);
      expect(tester.widget<TextField>(confField).obscureText, isTrue);

      // Toggle New Password
      await tester.tap(iconButtons.at(1));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(curField).obscureText, isFalse);
      expect(tester.widget<TextField>(newField).obscureText, isFalse);
      expect(tester.widget<TextField>(confField).obscureText, isTrue);

      // Toggle Confirm Password
      await tester.tap(iconButtons.at(2));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(curField).obscureText, isFalse);
      expect(tester.widget<TextField>(newField).obscureText, isFalse);
      expect(tester.widget<TextField>(confField).obscureText, isFalse);

      // Toggle Current Password back to obscured
      await tester.tap(iconButtons.at(0));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(curField).obscureText, isTrue);
      expect(tester.widget<TextField>(newField).obscureText, isFalse);
      expect(tester.widget<TextField>(confField).obscureText, isFalse);
    });
  });

  group('STAGE 2 — REAL ACTIONS: DYNAMIC PASSWORD STRENGTH METER', () {
    testWidgets('9. Dynamic password strength meter reflects input complexity', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final newField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );

      // Empty
      expect(find.text('Empty'), findsOneWidget);

      // 1 char (< 8) -> Empty / score 0
      await tester.enterText(newField, 'a');
      await tester.pump();
      expect(find.text('Empty'), findsOneWidget);

      // 8 chars lowercase -> Weak (score 1)
      await tester.enterText(newField, 'abcdefgh');
      await tester.pump();
      expect(find.text('Weak'), findsOneWidget);

      // 8 chars with number -> Fair (score 2)
      await tester.enterText(newField, 'abcdefg1');
      await tester.pump();
      expect(find.text('Fair'), findsOneWidget);

      // 10 chars with uppercase + number -> Good (score 3)
      await tester.enterText(newField, 'Abcdefgh12');
      await tester.pump();
      expect(find.text('Good'), findsOneWidget);

      // 10 chars with uppercase + number + symbol -> Strong (score 4)
      await tester.enterText(newField, 'Abcdefgh12!#');
      await tester.pump();
      expect(find.text('Strong'), findsOneWidget);
    });
  });

  group('STAGE 2 — REAL ACTIONS: EMAIL FIELD & PHOTO ACTIONS', () {
    testWidgets('10. Email field is strictly read-only with provider helper text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final emailField = find.widgetWithText(TextField, 'user@threadstock.app');
      final tf = tester.widget<TextField>(emailField);
      expect(tf.readOnly, isTrue);

      expect(
        find.text('Managed by authentication provider.'),
        findsOneWidget,
      );
    });

    testWidgets('11. Profile photo upload & remove are honestly disabled', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Upload photo'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(
        find.text(
          'Dedicated avatar bucket is not configured. Profile photo storage is disabled.',
        ),
        findsOneWidget,
      );

      // Verify tooltips describe reason for disabled state
      final uploadTooltip = tester.widget<Tooltip>(
        find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              w.message ==
                  'Profile photo upload requires a dedicated avatar storage bucket and policies to be configured on the server.',
        ),
      );
      expect(uploadTooltip, isNotNull);

      final removeTooltip = tester.widget<Tooltip>(
        find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              w.message == 'Profile photo removal is currently unavailable.',
        ),
      );
      expect(removeTooltip, isNotNull);
    });
  });

  group('STAGE 2 — REAL ACTIONS: ACTIVE SESSIONS', () {
    testWidgets(
      '12. Multiple simultaneous sessions: remote sessions provide live individual Sign out backed by revoke_user_session; direct call without client throws UnsupportedError',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        ProfilePage.skipSignOutConfirmation = true;

        // 3 simultaneous sessions
        final currSession = UserSession(
          sessionId: 'sess-curr-windows',
          userAgent:
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
          isCurrentSession: true,
        );

        final remoteIphone = UserSession(
          sessionId: 'sess-remote-iphone',
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          isCurrentSession: false,
        );

        final remoteTablet = UserSession(
          sessionId: 'sess-remote-tablet',
          userAgent:
              'Mozilla/5.0 (Linux; Android 14; SM-X910) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(hours: 4)),
          isCurrentSession: false,
        );

        final sessions = [currSession, remoteIphone, remoteTablet];
        final revokedIds = <String>[];
        UserSessionService.testSessionLoader = () => List.of(sessions);
        UserSessionService.testSignOutSession = (id) async {
          revokedIds.add(id);
          sessions.removeWhere((s) => s.sessionId == id);
        };

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Current session displays 'Current' and 'This device'
        expect(find.text('Chrome on Windows'), findsOneWidget);
        expect(find.text('This device'), findsOneWidget);
        expect(find.text('Current'), findsOneWidget);

        // Remote sessions display live 'Sign out' buttons
        expect(find.text('Safari on iOS'), findsOneWidget);
        expect(find.text('Chrome on Android'), findsOneWidget);
        expect(find.text('Sign out'), findsNWidgets(2));

        // Revoking one remote session removes only that session
        final iphoneSignOut = find.byKey(
          const ValueKey('sign_out_session_sess-remote-iphone'),
        );
        await tester.ensureVisible(iphoneSignOut);
        await tester.tap(iphoneSignOut);
        await tester.pumpAndSettle();

        expect(revokedIds, ['sess-remote-iphone']);
        expect(find.text('Safari on iOS'), findsNothing);
        expect(find.text('Chrome on Android'), findsOneWidget);
        expect(find.text('Chrome on Windows'), findsOneWidget);

        // Direct call to revoke a remote session without backend/test hook throws UnsupportedError
        UserSessionService.testSignOutSession = null;
        expect(
          UserSessionService.instance.signOutSession('sess-remote-tablet'),
          throwsA(isA<UnsupportedError>()),
        );

        // Direct call to revoke current session performs local sign-out
        AuthService.instance.setAuthenticatedForTesting(
          user: const User(
            id: 'sess-curr-windows',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01',
          ),
        );
        expect(AuthService.instance.isAuthenticated, isTrue);

        // Sign out current device directly
        await UserSessionService.instance.signOutSession('sess-curr-windows');
        expect(AuthService.instance.isAuthenticated, isFalse);
      },
    );

    testWidgets(
      '13. Sign out of all other sessions revokes all remote sessions across multiple devices',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // 3 simultaneous sessions
        final currSession = UserSession(
          sessionId: 'sess-curr-win',
          userAgent:
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
          isCurrentSession: true,
        );

        final remote1 = UserSession(
          sessionId: 'sess-remote-iphone',
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          isCurrentSession: false,
        );

        final remote2 = UserSession(
          sessionId: 'sess-remote-android',
          userAgent:
              'Mozilla/5.0 (Linux; Android 14; SM-X910) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(hours: 5)),
          isCurrentSession: false,
        );

        var sessions = [currSession, remote1, remote2];
        var signOutAllExecuted = false;

        UserSessionService.testSessionLoader = () => sessions;
        UserSessionService.testSignOutAllOtherSessions = () async {
          signOutAllExecuted = true;
          sessions = [currSession]; // all other sessions revoked on backend
        };

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // 2 remote sessions visible initially
        expect(find.text('Sign out of all other sessions'), findsOneWidget);
        expect(find.text('Safari on iOS'), findsOneWidget);
        expect(find.text('Chrome on Android'), findsOneWidget);

        // Tap Sign out of all other sessions
        await tester.tap(find.text('Sign out of all other sessions'));
        await tester.pumpAndSettle();
        if (find.text('Sign Out Others').evaluate().isNotEmpty) {
          await tester.tap(find.text('Sign Out Others'));
          await tester.pumpAndSettle();
        }

        expect(signOutAllExecuted, isTrue);
        expect(
          find.text('Signed out of all other sessions.'),
          findsOneWidget,
        );

        // Both remote sessions are revoked; only current remains
        expect(find.text('Sign out of all other sessions'), findsNothing);
        expect(find.text('Safari on iOS'), findsNothing);
        expect(find.text('Chrome on Android'), findsNothing);
        expect(find.text('Chrome on Windows'), findsOneWidget);
        expect(find.text('Current'), findsOneWidget);
      },
    );

    testWidgets('14. Active Sessions Retry button recovers from network error', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var attempts = 0;
      final successSession = UserSession(
        sessionId: 'sess-curr-recovered',
        userAgent:
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        createdAt: DateTime.now(),
        isCurrentSession: true,
      );

      UserSessionService.testSessionLoader = () {
        attempts++;
        if (attempts == 1) {
          throw Exception('Connection timeout');
        }
        return [successSession];
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Error state displayed with Retry button
      expect(
        find.text('Unable to load active sessions. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      // Tap Retry
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(
        find.text('Unable to load active sessions. Please try again.'),
        findsNothing,
      );
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
    });
  });

  group('STAGE 2 — REAL ACTIONS: NOTIFICATION SETTINGS & DANGER ZONE', () {
    testWidgets('15. Notification settings has zero falsely actionable controls', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Card must be present
      expect(find.text('Notification Settings'), findsOneWidget);
      expect(
        find.text('Notification channels unavailable in V1'),
        findsOneWidget,
      );
      expect(find.text('Unavailable in V1'), findsOneWidget);

      // Verify ZERO Switch, Checkbox, or Radio controls exist on the entire page
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(Radio), findsNothing);
    });

    testWidgets('16. Delete Account is strictly disabled (onPressed == null)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final deleteBtnFinder = find.widgetWithText(
        OutlinedButton,
        'Delete Account (Restricted)',
      );
      expect(deleteBtnFinder, findsOneWidget);

      final deleteBtn = tester.widget<OutlinedButton>(deleteBtnFinder);
      expect(
        deleteBtn.onPressed,
        isNull,
        reason:
            'Delete Account must be strictly null to protect tenant ledger data',
      );
    });

    testWidgets('17. Profile load failure displays Retry button and reloads', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var attempts = 0;
      final successProfile = const UserProfile(
        id: 'user-retry-1',
        firstName: 'Arthur',
        lastName: 'Dent',
      );

      UserProfileService.testProfileLoader = () {
        attempts++;
        if (attempts == 1) {
          throw Exception('RLS handshake failed');
        }
        return successProfile;
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Could not load profile: RLS handshake failed'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsWidgets);

      // Tap profile retry button
      final profileRetryFinder = find.widgetWithText(TextButton, 'Retry').first;
      await tester.tap(profileRetryFinder);
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('Arthur'), findsOneWidget);
      expect(find.text('Dent'), findsOneWidget);
    });
  });
}
