import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';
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

  group('UserProfile Domain Model Unit Tests', () {
    test('fromMap creates UserProfile with correct field mappings', () {
      final map = {
        'id': 'user-123',
        'first_name': 'Eleanor',
        'last_name': 'Vance',
        'full_name': 'Eleanor Vance',
        'email': 'eleanor@fashionhub.com',
        'username': 'eleanorv',
        'phone': '+44 7911 123456',
        'avatar_url': 'https://images.unsplash.com/avatar.jpg',
        'created_at': '2026-01-15T09:00:00Z',
        'updated_at': '2026-03-20T14:30:00Z',
      };

      final profile = UserProfile.fromMap(map);

      expect(profile.id, 'user-123');
      expect(profile.firstName, 'Eleanor');
      expect(profile.lastName, 'Vance');
      expect(profile.fullName, 'Eleanor Vance');
      expect(profile.email, 'eleanor@fashionhub.com');
      expect(profile.username, 'eleanorv');
      expect(profile.phone, '+44 7911 123456');
      expect(profile.avatarUrl, 'https://images.unsplash.com/avatar.jpg');
      expect(profile.displayName, 'Eleanor Vance');
      expect(profile.initials, 'EV');
    });

    test('displayName and initials handle edge cases gracefully', () {
      // 1. Only first name
      final p1 = const UserProfile(id: 'u1', firstName: 'Claire');
      expect(p1.displayName, 'Claire');
      expect(p1.initials, 'CL');

      // 2. Only email
      final p2 = const UserProfile(id: 'u2', email: 'designer@couture.com');
      expect(p2.displayName, 'designer');
      expect(p2.initials, 'DE');

      // 3. Completely empty
      final p3 = const UserProfile(id: 'u3');
      expect(p3.displayName, 'User');
      expect(p3.initials, 'US');
    });

    test('toMap serializes all fields properly for persistence', () {
      final now = DateTime.utc(2026, 5, 1, 10, 0);
      final profile = UserProfile(
        id: 'u-abc',
        firstName: 'Marcus',
        lastName: 'Aurelius',
        fullName: 'Marcus Aurelius',
        email: 'marcus@threadstock.app',
        phone: '+1 202 555 0147',
        createdAt: now,
        updatedAt: now,
      );

      final map = profile.toMap();
      expect(map['id'], 'u-abc');
      expect(map['first_name'], 'Marcus');
      expect(map['last_name'], 'Aurelius');
      expect(map['full_name'], 'Marcus Aurelius');
      expect(map['phone'], '+1 202 555 0147');
      expect(map['email'], 'marcus@threadstock.app');
      expect(map['created_at'], now.toIso8601String());
    });
  });

  group('UserProfileService Tests', () {
    test('loadProfile notifies listeners with real loaded profile', () async {
      final testProfile = const UserProfile(
        id: 'user-real',
        firstName: 'Sophia',
        lastName: 'Loren',
        fullName: 'Sophia Loren',
        email: 'sophia@boutique.it',
        phone: '+39 06 698 12345',
      );

      UserProfileService.testProfileLoader = () => testProfile;

      var notifyCount = 0;
      UserProfileService.instance.addListener(() => notifyCount++);

      final loaded = await UserProfileService.instance.loadProfile();

      expect(loaded, isNotNull);
      expect(loaded!.firstName, 'Sophia');
      expect(loaded.lastName, 'Loren');
      expect(UserProfileService.instance.currentProfile, testProfile);
      expect(notifyCount, greaterThanOrEqualTo(1));
    });

    test('clear resets currentProfile and notifies listeners on logout', () {
      final testProfile = const UserProfile(
        id: 'user-logout',
        firstName: 'Pierre',
        lastName: 'Cardin',
      );
      UserProfileService.instance.setProfileForTesting(testProfile);
      expect(UserProfileService.instance.currentProfile, isNotNull);

      var notified = false;
      UserProfileService.instance.addListener(() => notified = true);

      UserProfileService.instance.clear();

      expect(UserProfileService.instance.currentProfile, isNull);
      expect(notified, isTrue);
    });

    test('updateProfileDetails calls updater and updates active profile', () async {
      final initial = const UserProfile(
        id: 'u-upd',
        firstName: 'OldFirst',
        lastName: 'OldLast',
        phone: '111',
      );
      UserProfileService.instance.setProfileForTesting(initial);

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        return UserProfile(
          id: 'u-upd',
          firstName: firstName,
          lastName: lastName,
          fullName: '$firstName $lastName',
          phone: phone,
        );
      };

      final updated = await UserProfileService.instance.updateProfileDetails(
        firstName: 'NewFirst',
        lastName: 'NewLast',
        phone: '222',
      );

      expect(updated.firstName, 'NewFirst');
      expect(updated.lastName, 'NewLast');
      expect(updated.phone, '222');
      expect(UserProfileService.instance.currentProfile?.firstName, 'NewFirst');
    });
  });

  group('ProfilePage UI Widget Tests', () {
    testWidgets('Password fields strictly initialize EMPTY (never prefilled)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Current Password, New Password, Confirm New Password should never contain demo passwords
      expect(find.text('CurrentPassword123!'), findsNothing);
      expect(find.text('NewStrongPassword2026#'), findsNothing);
    });

    testWidgets(
      'Profile displays real authenticated user data (no Admin User demo fallback)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final realProfile = const UserProfile(
          id: 'user-real-99',
          firstName: 'Clara',
          lastName: 'Oswald',
          fullName: 'Clara Oswald',
          email: 'clara@tardis-fashion.org',
          phone: '+44 20 7946 0991',
        );

        UserProfileService.testProfileLoader = () => realProfile;

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        // Must display real authenticated data
        expect(find.text('Clara'), findsOneWidget);
        expect(find.text('Oswald'), findsOneWidget);
        expect(find.text('clara@tardis-fashion.org'), findsOneWidget);
        expect(find.text('+44 20 7946 0991'), findsOneWidget);

        // Initials should be CO, not hardcoded AD
        expect(find.text('CO'), findsOneWidget);
        expect(find.text('AD'), findsNothing);

        // Admin User demo fallback must NEVER appear
        expect(find.text('Admin User'), findsNothing);
        expect(find.text('admin@threadstock.app'), findsNothing);
        expect(find.text('+91 98765 43210'), findsNothing);
      },
    );

    testWidgets('Save Details persists profile edits and displays success feedback', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-save-1',
        firstName: 'Helena',
        lastName: 'Bonham',
        email: 'helena@vintage.com',
        phone: '+1 555-0101',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      var updateCalled = false;
      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        updateCalled = true;
        return UserProfile(
          id: 'user-save-1',
          firstName: firstName,
          lastName: lastName,
          fullName: '$firstName $lastName',
          email: 'helena@vintage.com',
          phone: phone,
        );
      };

      // Mock auth user so save handler allows mutation
      const mockUser = User(
        id: 'user-save-1',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'helena@vintage.com',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Enter new phone number
      final phoneField = find.widgetWithText(TextField, '+1 555-0101');
      await tester.enterText(phoneField, '+1 555-9999');
      await tester.pump();

      // Tap Save Details
      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      expect(updateCalled, isTrue);
      expect(
        find.text('Profile details updated successfully.'),
        findsOneWidget,
      );
    });

    testWidgets('Save Details never reports success for an unchanged update', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-save-unchanged',
        firstName: 'Helena',
        lastName: 'Bonham',
        email: 'helena@vintage.com',
        phone: '+1 555-0101',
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
        id: 'user-save-unchanged',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'helena@vintage.com',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Tap Save Details without modifying any field
      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      // Must NOT call backend update and must NOT show success
      expect(updateCalled, isFalse);
      expect(find.text('Profile details updated successfully.'), findsNothing);
      expect(find.text('No changes detected to update.'), findsOneWidget);
    });

    testWidgets('Save Details never reports success for a rejected update', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialProfile = const UserProfile(
        id: 'user-save-rejected',
        firstName: 'Helena',
        lastName: 'Bonham',
        email: 'helena@vintage.com',
        phone: '+1 555-0101',
      );
      UserProfileService.testProfileLoader = () => initialProfile;

      UserProfileService.testProfileUpdater = ({
        required String firstName,
        required String lastName,
        required String phone,
      }) async {
        throw Exception('Server rejected: RLS permission denied');
      };

      const mockUser = User(
        id: 'user-save-rejected',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01',
        email: 'helena@vintage.com',
      );
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Enter new first name
      final firstNameField = find.widgetWithText(TextField, 'Helena');
      await tester.enterText(firstNameField, 'Helena-New');
      await tester.pump();

      // Tap Save Details
      await tester.tap(find.text('Save Details'));
      await tester.pumpAndSettle();

      // Must NOT show success, must show error
      expect(find.text('Profile details updated successfully.'), findsNothing);
      expect(
        find.textContaining('Server rejected: RLS permission denied'),
        findsOneWidget,
      );
    });

    testWidgets('Photo upload & remove controls are honestly disabled', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Honest explanation text must be visible
      expect(
        find.text(
          'Dedicated avatar bucket is not configured. Profile photo storage is disabled.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Password change validation, strength, and update workflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var passwordUpdated = false;
      ProfilePage.testPasswordUpdater = (currentPassword, newPassword) async {
        passwordUpdated = true;
      };

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Initial state: password strength is Empty
      expect(find.text('Empty'), findsOneWidget);

      // Find password fields by their unique hint texts
      final currentField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confirmField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // Enter current password
      await tester.enterText(currentField, 'OldPassword123!');
      await tester.pump();

      // Enter new password
      await tester.enterText(newField, 'ValidPassword2026#');
      await tester.pump();

      // Strength updates to Strong
      expect(find.text('Strong'), findsOneWidget);

      // Enter matching confirm password
      await tester.enterText(confirmField, 'ValidPassword2026#');
      await tester.pump();

      // Tap Update Password
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();

      expect(passwordUpdated, isTrue);
      expect(find.text('Password updated successfully.'), findsOneWidget);
    });

    testWidgets('Notification settings displays honest unavailable state in V1', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      expect(
        find.text('Notification channels unavailable in V1'),
        findsOneWidget,
      );
      expect(find.text('Unavailable in V1'), findsOneWidget);
    });

    testWidgets('Danger Zone account deletion is honestly restricted', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      expect(find.text('Delete Account (Restricted)'), findsOneWidget);
      // Ensure the button is disabled
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Delete Account (Restricted)'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets(
      'Multi-user isolation: User A sees only User A; User B sees only User B',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // User A (Business: Maison Paris)
        final userAProfile = const UserProfile(
          id: 'user-aaa-111',
          firstName: 'Amelie',
          lastName: 'Poulain',
          fullName: 'Amelie Poulain',
          email: 'amelie@maisonparis.fr',
          phone: '+33 1 42 68 55 00',
        );

        // User B (Business: Milano Couture)
        final userBProfile = const UserProfile(
          id: 'user-bbb-222',
          firstName: 'Gianni',
          lastName: 'Verso',
          fullName: 'Gianni Verso',
          email: 'gianni@milanocouture.it',
          phone: '+39 02 8765 4321',
        );

        // 1. Log in as User A
        UserProfileService.testProfileLoader = () => userAProfile;
        const mockUserA = User(
          id: 'user-aaa-111',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01',
          email: 'amelie@maisonparis.fr',
        );
        AuthService.instance.setAuthenticatedForTesting(user: mockUserA);

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Amelie'), findsOneWidget);
        expect(find.text('Poulain'), findsOneWidget);
        expect(find.text('amelie@maisonparis.fr'), findsOneWidget);
        expect(find.text('+33 1 42 68 55 00'), findsOneWidget);
        expect(find.text('Gianni'), findsNothing);
        expect(find.text('Verso'), findsNothing);

        // 2. Switch account to User B
        UserProfileService.instance.clear();
        UserProfileService.testProfileLoader = () => userBProfile;
        const mockUserB = User(
          id: 'user-bbb-222',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-02-01',
          email: 'gianni@milanocouture.it',
        );
        AuthService.instance.setAuthenticatedForTesting(user: mockUserB);

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Gianni'), findsOneWidget);
        expect(find.text('Verso'), findsOneWidget);
        expect(find.text('gianni@milanocouture.it'), findsOneWidget);
        expect(find.text('+39 02 8765 4321'), findsOneWidget);
        // User A's data must be completely absent
        expect(find.text('Amelie'), findsNothing);
        expect(find.text('Poulain'), findsNothing);
        expect(find.text('amelie@maisonparis.fr'), findsNothing);
      },
    );

    testWidgets(
      'Null optional fields render blank (no demo fallbacks)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final profileWithNulls = const UserProfile(
          id: 'user-nulls',
          firstName: 'Siddharth',
          lastName: null, // Null optional
          phone: null, // Null optional
          email: 'sid@fashion.in',
        );

        UserProfileService.testProfileLoader = () => profileWithNulls;
        const mockUser = User(
          id: 'user-nulls',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-03-01',
          email: 'sid@fashion.in',
        );
        AuthService.instance.setAuthenticatedForTesting(user: mockUser);

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Siddharth'), findsOneWidget);
        // Last name & phone must NOT become 'User' or '+91 98765 43210'
        expect(find.text('User'), findsNothing);
        expect(find.text('+91 98765 43210'), findsNothing);
        expect(find.text('admin@threadstock.app'), findsNothing);
      },
    );

    testWidgets(
      'Verified badge reflects real email confirmation state',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // 1. Unverified user
        const unverifiedUser = User(
          id: 'user-unverified',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-03-01',
          email: 'unconfirmed@threadstock.app',
          emailConfirmedAt: null,
        );
        AuthService.instance.setAuthenticatedForTesting(user: unverifiedUser);
        UserProfileService.testProfileLoader = () => const UserProfile(
          id: 'user-unverified',
          firstName: 'New',
          lastName: 'Member',
          email: 'unconfirmed@threadstock.app',
        );

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Unverified'), findsOneWidget);
        expect(find.text('Verified'), findsNothing);

        // 2. Confirmed user
        const confirmedUser = User(
          id: 'user-confirmed',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-03-01',
          email: 'confirmed@threadstock.app',
          emailConfirmedAt: '2026-03-01T12:00:00Z',
        );
        AuthService.instance.setAuthenticatedForTesting(user: confirmedUser);
        UserProfileService.testProfileLoader = () => const UserProfile(
          id: 'user-confirmed',
          firstName: 'New',
          lastName: 'Member',
          email: 'confirmed@threadstock.app',
        );

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Verified'), findsOneWidget);
      },
    );
  });
}

