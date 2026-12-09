// ==============================================================================
// ThreadStock 5.0 — Authentication & Business Switch Routing Regression Tests
// Scope: Verifies fix for attempt walkthrough_evidence_20261026_123138:
//   1. Reported sequence: Operator signed in, transient network error on auth
//      stream does not demote authenticated status or drop to Login on switch.
//   2. Genuine unauthenticated & sign-out cases route to Login.
//   3. Definitive invalid session on auth stream clears session and routes to Login.
//   4. Expired session with network failure routes to Login.
//   5. Cold startup with unvalidated cached user does NOT grant access.
//   6. Incomplete onboarding requirements are preserved (routes to step, not overview).
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/auth/presentation/pages/login_page.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/onboarding/presentation/pages/onboarding_page.dart';

const String testOwnerUserId = 'b5859677-b28c-4154-8f10-444b2232770c';
const String completedBizId = '11111111-1111-1111-1111-111111111111';
const String targetQaBizId = 'd0000000-0000-0000-0000-000000000008';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthService.instance.resetForTesting();
    AuthService.instance.setOverrideClientForTesting(null);
    AppRouter.setAuthOverrideForTesting(null);
    AppBootstrapService.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    OnboardingRepository.instance.reset();
    OnboardingRepository.loadProgressForBusinessOverride = null;
    AuthorizationService.refreshAuthorizationOverride = null;
    CurrentBusinessService.accessibleBusinessesOverride = null;
  });

  tearDown(() {
    AuthService.instance.resetForTesting();
    AuthService.instance.setOverrideClientForTesting(null);
    AppRouter.setAuthOverrideForTesting(null);
    AppBootstrapService.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    OnboardingRepository.instance.reset();
    OnboardingRepository.loadProgressForBusinessOverride = null;
    AuthorizationService.refreshAuthorizationOverride = null;
    CurrentBusinessService.accessibleBusinessesOverride = null;
  });

  group('Reported Sequence: Switch Business with Transient Auth Stream Error', () {
    test(
      '1a. Transient network error on stream preserves AuthStatus.authenticated when session is unexpired',
      () {
        const testUser = User(
          id: testOwnerUserId,
          appMetadata: {},
          userMetadata: {'full_name': 'Azhar Owner'},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );
        final validSession = Session(
          accessToken: 'valid-test-access-token',
          tokenType: 'bearer',
          user: testUser,
          expiresIn: 3600, // unexpired
        );

        AuthService.instance.setAuthenticatedForTesting(
          user: testUser,
          session: validSession,
        );

        expect(AuthService.instance.status, AuthStatus.authenticated);
        expect(AuthService.instance.isAuthenticated, isTrue);

        // Simulate the exact exception logged during attempt 123138:
        final streamError = AuthRetryableFetchException(
          message: 'VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode.',
          statusCode: null,
        );

        // Invoke the error handler on the stream
        AuthService.instance.handleAuthStreamErrorForTesting(streamError);

        // Status must remain authenticated; authenticated state must NOT be demoted
        expect(AuthService.instance.status, AuthStatus.authenticated);
        expect(AuthService.instance.isAuthenticated, isTrue);
        expect(AuthService.instance.lastAuthError, contains('VERIFICATION AUTH GUARD'));
        expect(AppRouter.isUserAuthenticated, isTrue);
      },
    );

    test(
      '1b. Router evaluates active session as authenticated even if networkUnavailable is set',
      () {
        const testUser = User(
          id: testOwnerUserId,
          appMetadata: {},
          userMetadata: {'full_name': 'Azhar Owner'},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );
        final validSession = Session(
          accessToken: 'valid-test-access-token',
          tokenType: 'bearer',
          user: testUser,
          expiresIn: 3600,
        );

        AuthService.instance.setAuthenticatedForTesting(
          user: testUser,
          session: validSession,
        );

        // Force networkUnavailable status (e.g. socket drop while offline)
        AuthService.instance.setNetworkUnavailable(error: 'SocketException: Network unreachable');

        expect(AuthService.instance.status, AuthStatus.networkUnavailable);
        // AppRouter recognizes the active unexpired session and preserves route access
        expect(AppRouter.isUserAuthenticated, isTrue);
      },
    );

    testWidgets(
      '1c. Real AppShell business-switch handler and navigation with a transient auth error reaches onboarding without Login fallback',
      (tester) async {
        const testUser = User(
          id: testOwnerUserId,
          appMetadata: {},
          userMetadata: {'full_name': 'Azhar Owner'},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );
        final validSession = Session(
          accessToken: 'valid-test-access-token',
          tokenType: 'bearer',
          user: testUser,
          expiresIn: 3600,
        );

        AuthService.instance.setAuthenticatedForTesting(
          user: testUser,
          session: validSession,
        );
        // Initial active completed business context
        CurrentBusinessService.instance.setCurrentBusinessId(completedBizId);

        // Target business has completed business profile and location, but commerce is incomplete (Step 4)
        const targetProgress = OnboardingProgress(
          businessId: targetQaBizId,
          businessName: 'Stage2 Stock Count QA Boutique Ltd',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: false,
          isInventoryCompleted: false,
          isTeamCompleted: false,
          isOnboardingCompleted: false,
        );

        unawaited(OnboardingRepository.instance.saveProgress(targetProgress));
        OnboardingRepository.loadProgressForBusinessOverride = (bId) async => targetProgress;

        final targetBusiness = Business(
          id: targetQaBizId,
          ownerUserId: testOwnerUserId,
          legalName: 'Stage2 Stock Count QA Boutique Ltd',
          businessType: 'fashion_retail',
          countryCode: 'GB',
          currencyCode: 'GBP',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final completedBusiness = Business(
          id: completedBizId,
          ownerUserId: testOwnerUserId,
          legalName: 'Completed Boutique Ltd',
          businessType: 'fashion_retail',
          countryCode: 'GB',
          currencyCode: 'GBP',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        CurrentBusinessService.accessibleBusinessesOverride = () async => [
          AccessibleBusiness(
            business: completedBusiness,
            role: 'Owner',
            onboardingState: BusinessOnboardingState.complete,
            locationCountText: '1 location',
          ),
          AccessibleBusiness(
            business: targetBusiness,
            role: 'Owner',
            onboardingState: BusinessOnboardingState.incomplete,
            locationCountText: '1 location',
          ),
        ];

        AuthorizationService.refreshAuthorizationOverride = ({String? businessId}) async {};

        // Simulate app already bootstrapped in initial business
        AppBootstrapService.setLastResultForTesting(
          const BootstrapResult(
            initialRoute: AppRoutes.overview,
            businessId: completedBizId,
            isOnboardingCompleted: true,
            resumeStep: 7,
          ),
        );

        // Simulate transient auth stream error before switch
        AuthService.instance.handleAuthStreamErrorForTesting(
          AuthRetryableFetchException(
            message: 'VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode.',
          ),
        );

        expect(AuthService.instance.isAuthenticated, isTrue);

        // Pump real MaterialApp with AppRouter.onGenerateRoute and real AppShell
        await tester.pumpWidget(
          MaterialApp(
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const Scaffold(body: AppShell()),
          ),
        );
        await tester.pump();

        // Exercise the real AppShell business-switch handler
        final appShellState = tester.state<AppShellState>(find.byType(AppShell));
        await appShellState.handleBusinessSwitch(targetQaBizId);
        await tester.pumpAndSettle();

        // Verify business context switched to targetQaBizId
        expect(CurrentBusinessService.instance.currentBusinessId, targetQaBizId);

        // Verify navigation reached the required onboarding page (Step 4 Commerce) without Login fallback
        expect(find.byType(LoginPage), findsNothing);
        expect(find.byType(OnboardingPage), findsOneWidget);

        final onboardingWidget = tester.widget<OnboardingPage>(find.byType(OnboardingPage));
        expect(onboardingWidget.initialStep, 3); // 0-indexed Step 4 (Commerce)
      },
    );
  });

  group('Genuine Unauthenticated & Expired Session Cases', () {
    test('2a. Genuinely unauthenticated user routes to Login', () {
      AuthService.instance.setUnauthenticatedForTesting();

      expect(AuthService.instance.isAuthenticated, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.onboardingCommerce),
      );
      expect(route, isA<MaterialPageRoute>());
      expect(route.settings.name, AppRoutes.login);
    });

    test('2b. Definitive invalid session on stream triggers sessionInvalid and routes to Login', () {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final validSession = Session(
        accessToken: 'token',
        tokenType: 'bearer',
        user: testUser,
        expiresIn: 3600,
      );

      AuthService.instance.setAuthenticatedForTesting(
        user: testUser,
        session: validSession,
      );

      // Auth stream receives definitive session revocation
      final invalidSessionError = const AuthException(
        'Invalid Refresh Token: Already Used',
        statusCode: '400',
      );

      AuthService.instance.handleAuthStreamErrorForTesting(invalidSessionError);

      expect(AuthService.instance.status, AuthStatus.sessionInvalid);
      expect(AuthService.instance.isAuthenticated, isFalse);
      expect(AuthService.instance.currentUser, isNull);
      expect(AppRouter.isUserAuthenticated, isFalse);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route.settings.name, AppRoutes.login);
    });

    test('2c. Expired session with network failure is recognized as unauthenticated and routes to Login', () {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      // Expired session (JWT with exp far in past: timestamp 1000 in 1970)
      final header = base64Url.encode(utf8.encode('{"alg":"none","typ":"JWT"}')).replaceAll('=', '');
      final payload = base64Url.encode(utf8.encode('{"sub":"$testOwnerUserId","exp":1000}')).replaceAll('=', '');
      final expiredJwt = '$header.$payload.sig';

      final expiredSession = Session(
        accessToken: expiredJwt,
        tokenType: 'bearer',
        user: testUser,
      );

      expect(expiredSession.isExpired, isTrue);

      AuthService.instance.setAuthenticatedForTesting(
        user: testUser,
        session: expiredSession,
      );

      // Auth stream reports network failure during refresh of expired token
      final refreshNetworkError = AuthRetryableFetchException(
        message: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );

      AuthService.instance.handleAuthStreamErrorForTesting(refreshNetworkError);

      // Status becomes networkUnavailable because token is expired and cannot refresh
      expect(AuthService.instance.status, AuthStatus.networkUnavailable);
      // Router must NOT grant access to an expired session
      expect(AppRouter.isUserAuthenticated, isFalse);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route.settings.name, AppRoutes.login);
    });

    test('2d. Cold startup with unvalidated cached user does NOT grant route access', () {
      // In cold startup, session is pending validation
      AuthService.instance.setSessionPendingValidation();

      expect(AuthService.instance.status, AuthStatus.sessionPendingValidation);
      // Merely having a cached user must NOT grant access
      expect(AppRouter.isUserAuthenticated, isFalse);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route.settings.name, AppRoutes.login);
    });

    test('2e. Authenticated status with missing session demotes to networkUnavailable on transient error and denies access', () {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );

      // Authenticated status with missing/null session
      AuthService.instance.setAuthenticatedForTesting(
        user: testUser,
        session: null,
      );

      expect(AuthService.instance.status, AuthStatus.authenticated);
      expect(AuthService.instance.currentSession, isNull);

      // Direct access-denial assertion for missing session BEFORE any network error
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);
      final preErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(preErrorRoute.settings.name, AppRoutes.login);

      final transientError = AuthRetryableFetchException(
        message: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );

      AuthService.instance.handleAuthStreamErrorForTesting(transientError);

      // Explicitly requires non-null session: without a session, authenticated status is NOT preserved
      expect(AuthService.instance.status, AuthStatus.networkUnavailable);
      expect(AuthService.instance.isAuthenticated, isFalse);
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);

      final postErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(postErrorRoute.settings.name, AppRoutes.login);
    });

    test('2f. Actual unvalidated cached session followed by network failure cannot authorize route access', () {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final cachedSession = Session(
        accessToken: 'cached-token',
        tokenType: 'bearer',
        user: testUser,
        expiresIn: 3600, // unexpired
      );

      // 1. Cold startup restores cached session into sessionPendingValidation
      AuthService.instance.setCachedSessionForTesting(
        user: testUser,
        session: cachedSession,
        status: AuthStatus.sessionPendingValidation,
        sessionValidated: false, // NEVER validated against server
      );

      expect(AuthService.instance.status, AuthStatus.sessionPendingValidation);
      expect(AuthService.instance.isSessionValidated, isFalse);

      // Direct access-denial assertion for unvalidated session BEFORE any network error
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);
      final preErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(preErrorRoute.settings.name, AppRoutes.login);

      // Also verify unvalidated session under AuthStatus.authenticated BEFORE network error
      AuthService.instance.setAuthenticatedForTesting(
        user: testUser,
        session: cachedSession,
        sessionValidated: false, // unvalidated
      );
      expect(AuthService.instance.status, AuthStatus.authenticated);
      expect(AuthService.instance.isSessionValidated, isFalse);
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);
      final unvalidatedAuthRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(unvalidatedAuthRoute.settings.name, AppRoutes.login);

      // 2. Network failure occurs during server validation / refresh
      AuthService.instance.setNetworkUnavailable(
        error: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );

      expect(AuthService.instance.status, AuthStatus.networkUnavailable);
      expect(AuthService.instance.isSessionValidated, isFalse);
      expect(AuthService.instance.currentSession?.isExpired, isFalse);

      // Cached session presence alone MUST NOT authorize access after networkUnavailable
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);

      final postErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(postErrorRoute.settings.name, AppRoutes.login);
    });

    test('2g. Expired session without a preceding network error cannot bypass router checks and routes to Login', () {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final header = base64Url.encode(utf8.encode('{"alg":"none","typ":"JWT"}')).replaceAll('=', '');
      final payload = base64Url.encode(utf8.encode('{"sub":"$testOwnerUserId","exp":1000}')).replaceAll('=', '');
      final expiredJwt = '$header.$payload.sig';

      final expiredSession = Session(
        accessToken: expiredJwt,
        tokenType: 'bearer',
        user: testUser,
      );

      expect(expiredSession.isExpired, isTrue);

      // Status is authenticated, BUT session is expired (no network error occurred)
      AuthService.instance.setAuthenticatedForTesting(
        user: testUser,
        session: expiredSession,
      );

      expect(AuthService.instance.status, AuthStatus.authenticated);
      expect(AuthService.instance.currentSession?.isExpired, isTrue);

      // Early isAuthenticated return must NOT bypass session-expiry checks
      expect(AppRouter.isUserAuthenticated, isFalse);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route, isA<MaterialPageRoute>());
      expect(route.settings.name, AppRoutes.login);
    });

    test('2h. Session user mismatch does NOT preserve authenticated access on transient error', () {
      const testUserA = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      const testUserB = User(
        id: 'different-user-id-9999-999999999999',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final sessionForB = Session(
        accessToken: 'valid-test-access-token-b',
        tokenType: 'bearer',
        user: testUserB,
        expiresIn: 3600,
      );

      AuthService.instance.setAuthenticatedForTesting(
        user: testUserA,
        session: sessionForB, // Session does not match user A
      );

      expect(AuthService.instance.status, AuthStatus.authenticated);

      // Direct access-denial assertion for mismatched session BEFORE any network error
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);
      final preErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(preErrorRoute.settings.name, AppRoutes.login);

      final transientError = AuthRetryableFetchException(
        message: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );

      AuthService.instance.handleAuthStreamErrorForTesting(transientError);

      // Due to session user mismatch, authenticated access is NOT preserved
      expect(AuthService.instance.status, AuthStatus.networkUnavailable);
      expect(AuthService.instance.isSessionValidated, isFalse);
      expect(AuthService.instance.hasValidSessionAccess, isFalse);
      expect(AppRouter.isUserAuthenticated, isFalse);

      final postErrorRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(postErrorRoute.settings.name, AppRoutes.login);
    });

    test('2i. Real password login establishes validated session access and survives transient network error', () async {
      const testUser = User(
        id: testOwnerUserId,
        appMetadata: {},
        userMetadata: {'full_name': 'Real Login User'},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final validSession = Session(
        accessToken: 'real-password-login-valid-access-token',
        tokenType: 'bearer',
        user: testUser,
        expiresIn: 3600,
      );

      final fakeAuth = _FakePasswordLoginGoTrueClient(
        userToReturn: testUser,
        sessionToReturn: validSession,
      );
      final fakeSupabase = _FakeSupabaseClientWithAuth(fakeAuth);

      AuthService.instance.setOverrideClientForTesting(fakeSupabase);

      // Establish explicit completed-business fixture before expecting Overview
      CurrentBusinessService.instance.setCurrentBusinessId(completedBizId);
      const completedProgress = OnboardingProgress(
        businessId: completedBizId,
        businessName: 'Completed Boutique Ltd',
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: true,
        isInventoryCompleted: true,
        isTeamCompleted: true,
        isOnboardingCompleted: true,
      );
      unawaited(OnboardingRepository.instance.saveProgress(completedProgress));
      OnboardingRepository.loadProgressForBusinessOverride = (bId) async => completedProgress;
      AppBootstrapService.setLastResultForTesting(
        const BootstrapResult(
          initialRoute: AppRoutes.overview,
          businessId: completedBizId,
          isOnboardingCompleted: true,
          resumeStep: 7,
        ),
      );

      // Perform real signInWithPassword through AuthService
      final response = await AuthService.instance.signInWithPassword(
        email: 'owner@threadstock.io',
        password: 'ValidPassword123!',
      );

      expect(response.user?.id, testOwnerUserId);
      expect(response.session?.accessToken, 'real-password-login-valid-access-token');

      // Verify AuthService state after real password login
      expect(AuthService.instance.status, AuthStatus.authenticated);
      expect(AuthService.instance.currentUser?.id, testOwnerUserId);
      expect(AuthService.instance.currentSession?.accessToken, 'real-password-login-valid-access-token');
      expect(AuthService.instance.isSessionValidated, isTrue);
      expect(AuthService.instance.hasValidSessionAccess, isTrue);
      expect(AppRouter.isUserAuthenticated, isTrue);

      // Simulate transient network disruption on auth stream
      final transientError = AuthRetryableFetchException(
        message: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );
      AuthService.instance.handleAuthStreamErrorForTesting(transientError);

      // Status remains authenticated and route access is preserved because session was validated
      expect(AuthService.instance.status, AuthStatus.authenticated);
      expect(AuthService.instance.hasValidSessionAccess, isTrue);
      expect(AppRouter.isUserAuthenticated, isTrue);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route, isA<MaterialPageRoute>());
      expect(route.settings.name, AppRoutes.overview);
    });
  });

  group('Preservation of Legitimate Onboarding Invariants', () {
    test('3a. Incomplete business is NOT marked complete and preserves required onboarding step', () {
      const incompleteProgress = OnboardingProgress(
        businessId: targetQaBizId,
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: false, // Step 4
        isInventoryCompleted: false,
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );

      expect(incompleteProgress.isOnboardingCompleted, isFalse);
      expect(incompleteProgress.firstIncompleteStep, 4);

      final targetRoute = AppBootstrapService.routeForStep(incompleteProgress.firstIncompleteStep);
      expect(targetRoute, AppRoutes.onboardingCommerce);
    });

    test('3b. Fully completed business routes to Overview', () {
      const completedProgress = OnboardingProgress(
        businessId: completedBizId,
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: true,
        isInventoryCompleted: true,
        isTeamCompleted: true,
        isOnboardingCompleted: true,
      );

      expect(completedProgress.isOnboardingCompleted, isTrue);
      expect(completedProgress.firstIncompleteStep, 7);
    });
  });
}

class _FakePasswordLoginGoTrueClient extends Fake implements GoTrueClient {
  final User userToReturn;
  final Session sessionToReturn;

  _FakePasswordLoginGoTrueClient({
    required this.userToReturn,
    required this.sessionToReturn,
  });

  @override
  User? get currentUser => userToReturn;

  @override
  Session? get currentSession => sessionToReturn;

  @override
  Future<AuthResponse> signInWithPassword({
    String? email,
    required String password,
    String? phone,
    String? captchaToken,
  }) async {
    return AuthResponse(
      session: sessionToReturn,
      user: userToReturn,
    );
  }
}

class _FakeSupabaseClientWithAuth extends Fake implements SupabaseClient {
  final GoTrueClient _auth;
  _FakeSupabaseClientWithAuth(this._auth);

  @override
  GoTrueClient get auth => _auth;
}
