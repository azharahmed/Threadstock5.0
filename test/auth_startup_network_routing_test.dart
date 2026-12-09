import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/core/auth/auth_bootstrap.dart';
import 'package:threadstock/core/auth/auth_network_utils.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';

void main() {
  setUp(() {
    AppBootstrapService.clearSession();
    AuthBootstrapService.resetForTesting();
    AuthService.instance.resetForTesting();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
    OnboardingRepository.instance.reset();
  });

  tearDown(() {
    AppBootstrapService.clearSession();
    AuthBootstrapService.resetForTesting();
    AuthService.instance.resetForTesting();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
    OnboardingRepository.instance.reset();
  });

  group('AuthNetworkUtils Classification', () {
    test('Identifies DNS and host lookup failures as network errors', () {
      final err1 = const SocketException(
        'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );
      expect(AuthNetworkUtils.isNetworkError(err1), isTrue);

      final err2 = AuthRetryableFetchException(
        message: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
      );
      expect(AuthNetworkUtils.isNetworkError(err2), isTrue);

      final err3 = AuthRetryableFetchException(
        message:
            'Access token is expired and refreshing failed, statusCode: null',
      );
      expect(AuthNetworkUtils.isNetworkError(err3), isTrue);
    });

    test('Identifies definitive invalid session errors', () {
      const err1 = AuthException(
        'Invalid Refresh Token: Already Used',
        statusCode: '400',
      );
      expect(AuthNetworkUtils.isDefinitiveInvalidSession(err1), isTrue);
      expect(AuthNetworkUtils.isNetworkError(err1), isFalse);

      const err2 = AuthException('User not found', statusCode: '404');
      expect(AuthNetworkUtils.isDefinitiveInvalidSession(err2), isTrue);
      expect(AuthNetworkUtils.isNetworkError(err2), isFalse);

      const err3 = AuthException('Session not found', statusCode: '400');
      expect(AuthNetworkUtils.isDefinitiveInvalidSession(err3), isTrue);
      expect(AuthNetworkUtils.isNetworkError(err3), isFalse);
    });

    test(
      'Network error takes precedence over ambiguous refresh failure strings',
      () {
        final networkRefreshErr = AuthRetryableFetchException(
          message:
              'Access token is expired and refreshing failed, Failed host lookup',
        );
        expect(AuthNetworkUtils.isNetworkError(networkRefreshErr), isTrue);
        expect(
          AuthNetworkUtils.isDefinitiveInvalidSession(networkRefreshErr),
          isFalse,
        );
      },
    );
  });

  group('AppPreferencesService Cache Cleanup', () {
    test(
      'clearAuthDependentCache clears business/locations but preserves shortcut hints',
      () async {
        await AppPreferencesService.instance
            .markDashboardSearchShortcutHintSeen();
        await AppPreferencesService.instance.setCurrentBusinessId(
          '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af',
        );
        await AppPreferencesService.instance.setCurrentLocationId(
          '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af',
          'loc_123',
        );

        expect(
          AppPreferencesService.instance.currentBusinessId,
          '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af',
        );
        expect(
          await AppPreferencesService.instance
              .hasSeenDashboardSearchShortcutHint(),
          isTrue,
        );

        await AppPreferencesService.instance.clearAuthDependentCache();

        expect(AppPreferencesService.instance.currentBusinessId, isNull);
        expect(
          AppPreferencesService.instance.getCurrentLocationId(
            '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af',
          ),
          isNull,
        );
        // Keyboard shortcut hint MUST be preserved
        expect(
          await AppPreferencesService.instance
              .hasSeenDashboardSearchShortcutHint(),
          isTrue,
        );
      },
    );
  });

  group('Startup Routing Cases', () {
    test(
      'Case A — Valid user, internet available, completed business -> routes to /overview',
      () async {
        const userId = '11111111-2222-3333-4444-555555555555';
        const bizId = '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af';

        final user = const User(
          id: userId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );

        AuthService.instance.setAuthenticatedForTesting(user: user);

        final biz = Business(
          id: bizId,
          ownerUserId: userId,
          legalName: 'LaunchGrid',
          businessType: 'Retail',
          countryCode: 'US',
          currencyCode: 'USD',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        CurrentBusinessService.instance.setCurrentBusiness(biz);
        unawaited(OnboardingRepository.instance.saveProgress(
          const OnboardingProgress(
            isBusinessCompleted: true,
            isLocationCompleted: true,
            isCommerceCompleted: true,
            isInventoryCompleted: true,
            isTeamCompleted: true,
            isOnboardingCompleted: true,
            businessId: bizId,
          ),
        ));

        final result = await AppBootstrapService.bootstrap();

        expect(result.status, BootstrapStatus.authenticated);
        expect(result.initialRoute, AppRoutes.overview);
        expect(result.isOnboardingCompleted, isTrue);
        expect(result.businessId, bizId);
      },
    );

    test(
      'Case B — Valid user, network/DNS unavailable -> routes to /connection-error, NO onboarding, NO forced logout',
      () async {
        // Simulate session pending validation when network fails
        AuthService.instance.setSessionPendingValidation();
        AuthService.instance.setNetworkUnavailable(
          error: 'Failed host lookup: ahxyembxddwdtvvkdjeh.supabase.co',
        );

        final result = await AppBootstrapService.bootstrap();

        // Must NEVER route to onboarding on network failure
        expect(result.initialRoute, isNot(AppRoutes.onboarding));
        expect(result.initialRoute, AppRoutes.connectionError);
        expect(result.status, BootstrapStatus.networkUnavailable);

        // Must NOT force logout on transient network failure
        expect(AuthService.instance.status, AuthStatus.networkUnavailable);
        expect(AuthService.instance.status, isNot(AuthStatus.unauthenticated));
      },
    );

    test(
      'Case C — Deleted auth user, internet available -> clears session, routes to /login',
      () async {
        AuthService.instance.setSessionInvalid(
          error: 'Invalid Refresh Token: Already Used',
        );

        final result = await AppBootstrapService.bootstrap();

        expect(result.status, BootstrapStatus.unauthenticated);
        expect(result.initialRoute, AppRoutes.login);
        expect(result.businessId, isNull);
      },
    );

    test(
      'Case D — Fresh user with genuinely no business -> routes to /onboarding',
      () async {
        const userId = '22222222-3333-4444-5555-666666666666';

        final user = const User(
          id: userId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );

        AuthService.instance.setAuthenticatedForTesting(user: user);
        CurrentBusinessService.instance.clear();

        final result = await AppBootstrapService.bootstrap();

        // ONLY case where "no business" leads to onboarding
        expect(result.status, BootstrapStatus.noBusiness);
        expect(result.initialRoute, AppRoutes.onboarding);
        expect(result.businessId, isNull);
        expect(result.resumeStep, 1);
      },
    );
  });

  group('In-Flight Deduplication Guards', () {
    test(
      'AppBootstrapService reuses in-flight Future for concurrent calls',
      () async {
        const userId = '33333333-4444-5555-6666-777777777777';
        AuthService.instance.setAuthenticatedForTesting(
          user: const User(
            id: userId,
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01T00:00:00Z',
          ),
        );

        final future1 = AppBootstrapService.bootstrap();
        final future2 = AppBootstrapService.bootstrap();

        expect(identical(future1, future2), isTrue);

        final result1 = await future1;
        final result2 = await future2;

        expect(result1.initialRoute, result2.initialRoute);
      },
    );

    test(
      'CurrentBusinessService reuses in-flight Future for concurrent calls',
      () async {
        final future1 = CurrentBusinessService.instance
            .resolveCurrentBusinessId();
        final future2 = CurrentBusinessService.instance
            .resolveCurrentBusinessId();

        expect(identical(future1, future2), isTrue);

        final res1 = await future1;
        final res2 = await future2;

        expect(res1, res2);
      },
    );
  });
}
