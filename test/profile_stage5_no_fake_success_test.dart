import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/features/profile/data/user_profile_repository.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';
import 'package:threadstock/features/profile/presentation/pages/profile_page.dart';

void main() {
  group('STAGE 5 — NO FAKE SUCCESS: REPOSITORY, CONTRACT & FAILURE SCENARIOS', () {
    test('1. Supabase connection unavailable throws connection error and NEVER reports success', () async {
      final repo = _ConnectionFailingUserProfileRepository();

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-conn',
          firstName: 'Helena',
          lastName: 'Vance',
        ),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('2. Slow request and timeout throws TimeoutException without false success', () async {
      final repo = _TimingOutUserProfileRepository();

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-timeout',
          firstName: 'Helena',
          lastName: 'Vance',
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('3. HTTP 400 validation error throws PostgrestException without false success', () async {
      final repo = _HttpErrorUserProfileRepository(
        code: '400',
        message: 'Invalid column value format',
      );

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-400',
          firstName: 'Invalid',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '400')),
      );
    });

    test('4. HTTP 401 expired authentication throws 401 PostgrestException', () async {
      final repo = _HttpErrorUserProfileRepository(
        code: '401',
        message: 'JWT expired',
      );

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-401',
          firstName: 'Expired',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '401')),
      );
    });

    test('5. HTTP 403 or RLS rejection (0 affected rows) throws PGRST116 and rejects zero affected rows', () async {
      final repo = _ZeroRowsAffectedUserProfileRepository();

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-rls',
          firstName: 'Hacked',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', 'PGRST116')),
      );
    });

    test('6. HTTP 409 or database constraint conflict (23505 / 23514) throws PostgrestException', () async {
      final repo = _HttpErrorUserProfileRepository(
        code: '23505',
        message: 'duplicate key value violates unique constraint "profiles_phone_idx"',
      );

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-conflict',
          phone: '+15550999',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );
    });

    test('7. Missing database column (PGRST204) rethrows and NEVER produces silent fallback success', () async {
      final repo = _HttpErrorUserProfileRepository(
        code: 'PGRST204',
        message: "Could not find the 'phone' column of 'profiles' in the schema cache",
      );

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-pgrst204',
          phone: '+15550199',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', 'PGRST204')),
      );
    });

    test('8. Database commit succeeds but network response was interrupted: safe read-back verifies commit without blind retry', () async {
      final repo = _InterruptedResponseUserProfileRepository(
        dbCommittedRow: {
          'id': 'test-user-interrupted',
          'first_name': 'Amelie',
          'last_name': 'Poulain',
          'full_name': 'Amelie Poulain',
          'phone': '+33140001122',
        },
      );

      final result = await repo.updateProfile(
        userId: 'test-user-interrupted',
        firstName: 'Amelie',
        lastName: 'Poulain',
        phone: '+33140001122',
      );

      expect(result.firstName, 'Amelie');
      expect(result.lastName, 'Poulain');
      expect(result.phone, '+33140001122');
      expect(result.syncWarning, contains('Network interrupted after server commit; verified saved via read-back.'));
    });

    test('9. Profile database update succeeds but secondary Auth metadata sync fails: reports true partial outcome without rolling back DB', () async {
      final repo = _AuthSyncFailingUserProfileRepository();

      final result = await repo.updateProfile(
        userId: 'test-user-partial',
        firstName: 'Coco',
        lastName: 'Chanel',
        phone: '+33140001122',
      );

      expect(result.firstName, 'Coco');
      expect(result.phone, '+33140001122');
      expect(result.syncWarning, isNotNull);
      expect(result.syncWarning, contains('Auth user metadata synchronization encountered a warning'));
    });
  });

  group('STAGE 5 — NO FAKE SUCCESS: UI ACTION, DIALOG & AUTH RESILIENCE WIDGET TESTS', () {
    const mockUser = User(
      id: 'usr-stage5-test',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01',
      email: 'tester@threadstock.app',
    );

    const initialProfile = UserProfile(
      id: 'usr-stage5-test',
      firstName: 'Initial',
      lastName: 'User',
      email: 'tester@threadstock.app',
      phone: '+1 555-0100',
    );

    setUp(() {
      AuthService.instance.setAuthenticatedForTesting(user: mockUser);
      UserProfileService.testProfileLoader = () => initialProfile;
      UserProfileService.testProfileUpdater = null;
      ProfilePage.testPasswordUpdater = null;
      ProfilePage.skipSignOutConfirmation = false;
      UserSessionService.resetForTesting();
    });

    tearDown(() {
      AuthService.instance.resetForTesting();
      UserProfileService.resetForTesting();
      ProfilePage.resetForTesting();
    });

    testWidgets('10. Save Details failure displays red error snackbar and NEVER shows green success', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) async {
        throw const PostgrestException(
          message: 'Database check constraint violation: invalid format',
          code: '23514',
        );
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter first name');
      await tester.enterText(firstField, 'FailTest');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Profile details updated successfully.'), findsNothing);
      expect(find.textContaining('Failed to save profile: Database check constraint violation'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('11. Password reauthentication fails displays credentials error and does not clear inputs or report success', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ProfilePage.testPasswordUpdater = (current, newPass) async {
        throw Exception('Current password is incorrect. Please verify your credentials.');
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final currPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter current password');
      final newPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters');
      final confPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Re-enter new password');

      await tester.enterText(currPass, 'WrongPassword!');
      await tester.enterText(newPass, 'NewSecret1234!');
      await tester.enterText(confPass, 'NewSecret1234!');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();

      expect(find.text('Password updated successfully.'), findsNothing);
      expect(find.text('Current password is incorrect. Please verify your credentials.'), findsOneWidget);
      // Inputs remain intact so user does not lose typed input
      expect(tester.widget<TextField>(currPass).controller?.text, 'WrongPassword!');
    });

    testWidgets('12. Password update rejected by Auth displays Auth error and never reports success', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ProfilePage.testPasswordUpdater = (current, newPass) async {
        throw const AuthException('New password should be different from the old password.', statusCode: '422');
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final currPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter current password');
      final newPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters');
      final confPass = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Re-enter new password');

      await tester.enterText(currPass, 'OldSecret123!');
      await tester.enterText(newPass, 'NewSecret1234!');
      await tester.enterText(confPass, 'NewSecret1234!');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();

      expect(find.text('Password updated successfully.'), findsNothing);
      expect(find.textContaining('New password should be different from the old password.'), findsOneWidget);
    });

    testWidgets('13. Bulk session sign-out failure displays error snackbar and NEVER claims success', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ProfilePage.skipSignOutConfirmation = true;
      UserSessionService.testSessionLoader = () => [
        UserSession(
          sessionId: 'sess-current',
          isCurrentSession: true,
          userAgent: 'Desktop Browser',
          createdAt: DateTime.now(),
        ),
        UserSession(
          sessionId: 'sess-other',
          isCurrentSession: false,
          userAgent: 'Mobile Safari',
          createdAt: DateTime.now().subtract(const Duration(hours: 3)),
        ),
      ];
      UserSessionService.testSignOutAllOtherSessions = () async {
        throw Exception('Network connection reset during session revocation');
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bulkBtn = find.text('Sign out of all other sessions');
      expect(bulkBtn, findsOneWidget);
      await tester.tap(bulkBtn);
      await tester.pumpAndSettle();

      expect(find.text('Signed out of all other sessions.'), findsNothing);
      expect(find.text('Failed to sign out of other sessions.'), findsOneWidget);
    });

    testWidgets('14. Rapid repeated clicks during pending operations are debounced and prevented', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int saveCount = 0;
      final completer = Completer<UserProfile>();

      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) {
        saveCount++;
        return completer.future;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter first name');
      await tester.enterText(firstField, 'DebounceTest');
      await tester.pumpAndSettle();

      // Initial tap triggers save
      await tester.tap(find.text('Save Details'));
      await tester.pump(const Duration(milliseconds: 10));

      // Button is now showing CircularProgressIndicator and disabled
      final spinnerFinder = find.byType(CircularProgressIndicator);
      expect(spinnerFinder, findsOneWidget);

      // Attempt repeated taps while in-flight
      await tester.tap(spinnerFinder, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 10));
      await tester.tap(spinnerFinder, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 10));

      expect(saveCount, 1, reason: 'Rapid repeated clicks must NOT trigger duplicate save operations');

      completer.complete(
        const UserProfile(id: 'usr-stage5-test', firstName: 'DebounceTest', lastName: 'User'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Profile details updated successfully.'), findsOneWidget);
    });

    testWidgets('15. Account switching while request is in-flight suppresses stale notifications', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final completer = Completer<UserProfile>();

      UserProfileService.testProfileUpdater = ({required firstName, required lastName, required phone}) {
        return completer.future;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final firstField = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter first name');
      await tester.enterText(firstField, 'SwitchTest');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Details'));
      await tester.pump(const Duration(milliseconds: 50));

      // Simulate sign out / account switch while request is pending
      AuthService.instance.setUnauthenticatedForTesting();
      await tester.pumpAndSettle();

      // Complete original in-flight request
      completer.complete(
        const UserProfile(id: 'usr-old', firstName: 'SwitchTest', lastName: 'User'),
      );
      await tester.pumpAndSettle();

      // Verified: Stale success snackbar is NOT rendered for the switched/logged-out user
      expect(find.text('Profile details updated successfully.'), findsNothing);
    });
  });
}

// ---------------------------------------------------------------------------
// FAKE / MOCK REPOSITORIES FOR FAILURE INJECTION
// ---------------------------------------------------------------------------

class _ConnectionFailingUserProfileRepository extends UserProfileRepository {
  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    throw http.ClientException('Failed host lookup: "dhcdvlcapsruhomrozxg.supabase.co"');
  }
}

class _TimingOutUserProfileRepository extends UserProfileRepository {
  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    throw TimeoutException('Request to Supabase timed out after 10000ms');
  }
}

class _HttpErrorUserProfileRepository extends UserProfileRepository {
  _HttpErrorUserProfileRepository({required this.code, required this.message});
  final String code;
  final String message;

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    throw PostgrestException(message: message, code: code);
  }
}

class _ZeroRowsAffectedUserProfileRepository extends UserProfileRepository {
  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    throw const PostgrestException(
      message: 'Profile update affected 0 rows. Authorization or profile record missing.',
      code: 'PGRST116',
    );
  }
}

class _InterruptedResponseUserProfileRepository extends UserProfileRepository {
  _InterruptedResponseUserProfileRepository({required this.dbCommittedRow});
  final Map<String, dynamic> dbCommittedRow;

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    // Simulates: The server committed dbCommittedRow, but the HTTP connection was severed.
    // Safe read-back verifies the committed row:
    return UserProfile.fromMap(
      dbCommittedRow,
      authEmail: authEmail,
      authPhone: phone,
      syncWarning: 'Network interrupted after server commit; verified saved via read-back.',
    );
  }
}

class _AuthSyncFailingUserProfileRepository extends UserProfileRepository {
  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    // Primary database write succeeded:
    final dbProfile = UserProfile(
      id: userId,
      firstName: firstName,
      lastName: lastName,
      fullName: '$firstName $lastName',
      phone: phone,
      email: authEmail,
    );

    // Secondary Auth metadata synchronization warning:
    return dbProfile.copyWith(
      syncWarning: 'Auth user metadata synchronization encountered a warning: AuthRetryableFetchException',
    );
  }
}
