import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';
import 'package:threadstock/features/profile/presentation/pages/profile_page.dart';

void main() {
  setUp(() {
    UserSessionService.resetForTesting();
  });

  tearDown(() {
    UserSessionService.resetForTesting();
  });

  group('UserSession Domain Model & User-Agent Parsing', () {
    test('macOS Chrome UA → Chrome on macOS', () {
      const ua =
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
      expect(UserSession.parseBrowser(ua), 'Chrome');
      expect(UserSession.parseOs(ua), 'macOS');
      expect(UserSession.parseSafeDeviceLabel(ua), 'Chrome on macOS');
    });

    test('iOS Safari UA → Safari on iOS', () {
      const ua =
          'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';
      expect(UserSession.parseBrowser(ua), 'Safari');
      expect(UserSession.parseOs(ua), 'iOS');
      expect(UserSession.parseSafeDeviceLabel(ua), 'Safari on iOS');
    });

    test('Windows Chrome UA → Chrome on Windows', () {
      const ua =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
      expect(UserSession.parseBrowser(ua), 'Chrome');
      expect(UserSession.parseOs(ua), 'Windows');
      expect(UserSession.parseSafeDeviceLabel(ua), 'Chrome on Windows');
    });

    test('Windows Edge UA → Edge on Windows', () {
      const ua =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Edg/120.0.0.0';
      expect(UserSession.parseBrowser(ua), 'Edge');
      expect(UserSession.parseOs(ua), 'Windows');
      expect(UserSession.parseSafeDeviceLabel(ua), 'Edge on Windows');
    });

    test('Linux Firefox UA → Firefox on Linux', () {
      const ua =
          'Mozilla/5.0 (X11; Linux x86_64; rv:109.0) Gecko/20100101 Firefox/119.0';
      expect(UserSession.parseBrowser(ua), 'Firefox');
      expect(UserSession.parseOs(ua), 'Linux');
      expect(UserSession.parseSafeDeviceLabel(ua), 'Firefox on Linux');
    });

    test('unknown UA → safe generic label', () {
      expect(UserSession.parseSafeDeviceLabel(null), 'Unknown device');
      expect(UserSession.parseSafeDeviceLabel(''), 'Unknown device');
      expect(UserSession.parseSafeDeviceLabel('   '), 'Unknown device');
      expect(
        UserSession.parseSafeDeviceLabel('CustomBot/1.0'),
        'Unknown device',
      );
      expect(UserSession.parseBrowser('CustomBot/1.0'), 'Unknown browser');
    });

    test('no exact hardware model invented across any user-agent string', () {
      final sampleUas = [
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)',
        'Mozilla/5.0 (Linux; Android 14; SM-S918B)',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
        'Dart/3.0 (dart:io)',
        'Unknown',
      ];

      for (final ua in sampleUas) {
        final label = UserSession.parseSafeDeviceLabel(ua);
        expect(label.toLowerCase(), isNot(contains('macbook')));
        expect(label.toLowerCase(), isNot(contains('iphone 15')));
        expect(label.toLowerCase(), isNot(contains('dell xps')));
        expect(label.toLowerCase(), isNot(contains('galaxy')));
      }
    });

    test(
      'lastActiveAt follows order: refreshed_at -> updated_at -> created_at',
      () {
        final t1 = DateTime(2026, 10, 10, 10, 0);
        final t2 = DateTime(2026, 10, 10, 11, 0);
        final t3 = DateTime(2026, 10, 10, 12, 0);

        // 1. refreshed_at has priority
        final s1 = UserSession(
          sessionId: 's1',
          createdAt: t1,
          updatedAt: t2,
          refreshedAt: t3,
        );
        expect(s1.lastActiveAt, t3);

        // 2. updated_at is next if refreshed_at is null
        final s2 = UserSession(
          sessionId: 's2',
          createdAt: t1,
          updatedAt: t2,
          refreshedAt: null,
        );
        expect(s2.lastActiveAt, t2);

        // 3. created_at is fallback
        final s3 = UserSession(
          sessionId: 's3',
          createdAt: t1,
          updatedAt: null,
          refreshedAt: null,
        );
        expect(s3.lastActiveAt, t1);
      },
    );

    test(
      'formatLastActive renders Just now, min ago, hours ago, and formatted date',
      () {
        final now = DateTime(2026, 10, 10, 12, 0);

        // < 1 min
        expect(
          UserSession.formatLastActive(
            now.subtract(const Duration(seconds: 30)),
            now: now,
          ),
          'Just now',
        );

        // 12 min ago
        expect(
          UserSession.formatLastActive(
            now.subtract(const Duration(minutes: 12)),
            now: now,
          ),
          '12 min ago',
        );

        // 2 hours ago
        expect(
          UserSession.formatLastActive(
            now.subtract(const Duration(hours: 2)),
            now: now,
          ),
          '2 hours ago',
        );

        // >= 24 hours: formatted date/time (e.g. Oct 8, 8:30 AM/PM)
        final pastDate = DateTime(2026, 10, 8, 20, 30);
        final formatted = UserSession.formatLastActive(pastDate, now: now);
        expect(formatted, contains('Oct 8'));
      },
    );

    test('expired session → excluded by isExpired()', () {
      final now = DateTime(2026, 10, 10, 12, 0);

      final expiredSession = UserSession(
        sessionId: 'expired',
        notAfter: now.subtract(const Duration(minutes: 5)),
      );
      expect(expiredSession.isExpired(now: now), isTrue);

      final validSession = UserSession(
        sessionId: 'valid',
        notAfter: now.add(const Duration(hours: 2)),
      );
      expect(validSession.isExpired(now: now), isFalse);

      final noExpirySession = const UserSession(
        sessionId: 'no-expiry',
        notAfter: null,
      );
      expect(noExpirySession.isExpired(now: now), isFalse);
    });

    test(
      'IP address formatting: uses real IP if present, otherwise "IP unavailable"',
      () {
        const sWithIp = UserSession(sessionId: 's1', ipAddress: '103.42.11.89');
        expect(sWithIp.formattedIp, '103.42.11.89');

        const sWithoutIp = UserSession(sessionId: 's2', ipAddress: null);
        expect(sWithoutIp.formattedIp, 'IP unavailable');

        const sEmptyIp = UserSession(sessionId: 's3', ipAddress: '   ');
        expect(sEmptyIp.formattedIp, 'IP unavailable');
      },
    );
  });

  group('ProfilePage Active Sessions UI Widget Tests', () {
    testWidgets(
      '1 real current session → one row, marked Current, no fake mobile rows',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final currentSession = UserSession(
          sessionId: 'session-curr-1',
          userAgent:
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
          isCurrentSession: true,
        );

        UserSessionService.testSessionLoader = () => [currentSession];

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        // Exactly 1 session row
        expect(find.text('Active Sessions'), findsOneWidget);
        expect(find.text('Chrome on Windows'), findsOneWidget);
        expect(find.text('This device'), findsOneWidget);
        expect(find.text('Current'), findsOneWidget);

        // No fake placeholder hardware or sessions
        expect(find.text('Apple MacBook Pro'), findsNothing);
        expect(find.text('iPhone 15 Pro'), findsNothing);
        expect(find.text('103.42.11.89'), findsNothing);
        expect(find.text('103.42.11.90'), findsNothing);

        // No other sessions, so "Sign out of all other sessions" action is not displayed
        expect(find.text('Sign out of all other sessions'), findsNothing);
        // Current session row has no "Sign out" button
        expect(find.text('Sign out'), findsNothing);
      },
    );

    testWidgets('2 sessions → only correct session marked Current', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final session1 = UserSession(
        sessionId: 'session-curr',
        userAgent:
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
        isCurrentSession: true,
      );

      final session2 = UserSession(
        sessionId: 'session-other',
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        isCurrentSession: false,
      );

      UserSessionService.testSessionLoader = () => [session1, session2];

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Current session
      expect(find.text('Chrome on macOS'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);

      // Other session
      expect(find.text('Safari on iOS'), findsOneWidget);
      // Exactly 1 'This device' badge
      expect(find.text('This device'), findsOneWidget);
      // Other session has live 'Sign out' button backed by revoke_user_session RPC
      expect(find.text('Sign out'), findsOneWidget);

      // Top action 'Sign out of all other sessions' is available
      expect(find.text('Sign out of all other sessions'), findsOneWidget);
    });

    testWidgets('expired session is excluded from display', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final currentSession = UserSession(
        sessionId: 'session-curr',
        userAgent:
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        isCurrentSession: true,
      );

      final expiredSession = UserSession(
        sessionId: 'session-expired',
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
        createdAt: DateTime.now().subtract(const Duration(days: 30)),
        notAfter: DateTime.now().subtract(const Duration(days: 1)),
        isCurrentSession: false,
      );

      UserSessionService.testSessionLoader = () => [
        currentSession,
        expiredSession,
      ];

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Only the active, non-expired session is displayed
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.text('Safari on iOS'), findsNothing);
    });

    testWidgets(
      'individual remote session sign out invokes revoke_user_session and removes only that session; falls back to UnsupportedError when unconfigured',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        ProfilePage.skipSignOutConfirmation = true;
        addTearDown(ProfilePage.resetForTesting);

        final currentSession = UserSession(
          sessionId: 'session-curr',
          userAgent:
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
          isCurrentSession: true,
        );

        final otherSession = UserSession(
          sessionId: 'session-other',
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          isCurrentSession: false,
        );

        final sessions = <UserSession>[currentSession, otherSession];
        final revokedIds = <String>[];
        UserSessionService.testSessionLoader = () => List.of(sessions);
        UserSessionService.testSignOutSession = (sessionId) async {
          revokedIds.add(sessionId);
          sessions.removeWhere((s) => s.sessionId == sessionId);
        };

        await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
        await tester.pumpAndSettle();

        expect(find.text('Safari on iOS'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);

        // Tap per-session Sign out button
        await tester.ensureVisible(find.text('Sign out'));
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();

        expect(revokedIds, ['session-other']);
        expect(find.text('Safari on iOS'), findsNothing);
        expect(find.text('Chrome on macOS'), findsOneWidget);

        // Direct programmatic call without backend/test hook still throws UnsupportedError
        UserSessionService.testSignOutSession = null;
        expect(
          UserSessionService.instance.signOutSession('session-other'),
          throwsA(isA<UnsupportedError>()),
        );
      },
    );

    testWidgets('sign out all other sessions → current remains', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final currentSession = UserSession(
        sessionId: 'session-curr',
        userAgent:
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
        isCurrentSession: true,
      );

      final otherSession1 = UserSession(
        sessionId: 'session-other-1',
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        isCurrentSession: false,
      );

      var sessions = [currentSession, otherSession1];
      var signOutAllCalled = false;

      UserSessionService.testSessionLoader = () => sessions;
      UserSessionService.testSignOutAllOtherSessions = () async {
        signOutAllCalled = true;
        sessions = [currentSession]; // backend revoked all other sessions
      };

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      expect(find.text('Sign out of all other sessions'), findsOneWidget);

      await tester.tap(find.text('Sign out of all other sessions'));
      await tester.pumpAndSettle();

      // Confirm revocation in the confirmation dialog
      expect(find.text('Sign out of all other sessions?'), findsOneWidget);
      await tester.tap(find.text('Sign Out Others'));
      await tester.pumpAndSettle();

      expect(signOutAllCalled, isTrue);
      // Current session remains
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      // Other session is removed
      expect(find.text('Safari on iOS'), findsNothing);
      expect(find.text('Sign out of all other sessions'), findsNothing);
    });

    testWidgets('backend error → error state, not fake sessions', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      UserSessionService.testSessionLoader = () {
        throw Exception('Network error fetching sessions');
      };

      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pumpAndSettle();

      // Error message and retry button are displayed
      expect(
        find.text('Unable to load active sessions. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      // Absolutely no fake sessions shown
      expect(find.text('Apple MacBook Pro'), findsNothing);
      expect(find.text('iPhone 15 Pro'), findsNothing);
      expect(find.text('103.42.11.89'), findsNothing);
    });
  });
}
