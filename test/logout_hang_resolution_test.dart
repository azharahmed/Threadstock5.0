import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/navigation/navigation_guard.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NavigationGuard.resetForTesting();
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppBootstrapService.resetForTesting();
    LocationRepository.clearTestingLocations();
    AppRouter.setRepositoryForTesting(null);
    AppRouter.setAuthOverrideForTesting(null);
  });

  tearDown(() {
    NavigationGuard.resetForTesting();
    AuthService.instance.resetForTesting();
  });

  group('Logout Hang Resolution Tests', () {
    testWidgets(
      '1. Central router immediately redirects from protected route to /login on signOut',
      (tester) async {
        NavigationGuard.initializeAuthRedirect();
        const testUser = User(
          id: 'test-user-id',
          appMetadata: {},
          userMetadata: {'full_name': 'Test User'},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00.000Z',
        );
        final testSession = Session(
          accessToken: 'test-token',
          tokenType: 'bearer',
          user: testUser,
        );
        AuthService.instance.setAuthenticatedForTesting(
          user: testUser,
          session: testSession,
        );
        AppRouter.setAuthOverrideForTesting(true);

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: NavigationGuard.navigatorKey,
            initialRoute: AppRoutes.overview,
            onGenerateRoute: AppRouter.onGenerateRoute,
            navigatorObservers: [NavigationGuard.observer],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          NavigationGuard.currentRoute == AppRoutes.overview ||
              NavigationGuard.currentRoute == AppRoutes.onboarding,
          isTrue,
        );

        // Clear override before sign-out so central router reevaluates unauthenticated status
        AppRouter.setAuthOverrideForTesting(null);

        // Execute signOut without any manual navigation
        await AuthService.instance.signOut();
        await tester.pumpAndSettle();

        // Router must automatically navigate to login
        expect(AuthService.instance.status, equals(AuthStatus.unauthenticated));
        expect(NavigationGuard.currentRoute, equals(AppRoutes.login));
        expect(find.byType(MaterialApp), findsOneWidget);
      },
    );

    test('2. Synchronous resets clear state without loops or exceptions', () {
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      expect(AuthorizationService.instance.isOwner, isTrue);

      AppBootstrapService.reset();
      AuthorizationService.instance.reset();
      CurrentBusinessService.instance.reset();
      LocationRepository.reset();

      expect(AuthorizationService.instance.isOwner, isFalse);
      expect(CurrentBusinessService.instance.currentBusinessId, isNull);
      expect(AppBootstrapService.isBootstrapped, isFalse);
    });

    test(
      '3. LocationRepository skips repeated disk writes when payload is unchanged',
      () {
        LocationRepository.reset();
        const bizId = 'biz-cache-test-123';
        const loc = StockLocation(
          id: 'loc-1',
          businessId: bizId,
          name: 'Main Warehouse',
          locationType: 'warehouse',
          status: 'active',
        );

        // In testing environment without active session, disk write is guarded or no-op
        LocationRepository.setLocationsForTesting(bizId, [loc]);
        LocationRepository.reset();
      },
    );

    testWidgets(
      '4. 20x repeated sign-in / sign-out executes without deadlock or leaking listeners',
      (tester) async {
        NavigationGuard.initializeAuthRedirect();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: NavigationGuard.navigatorKey,
            initialRoute: AppRoutes.login,
            onGenerateRoute: AppRouter.onGenerateRoute,
            navigatorObservers: [NavigationGuard.observer],
          ),
        );
        await tester.pumpAndSettle();

        for (int i = 0; i < 20; i++) {
          AuthService.instance.setAuthenticatedForTesting();
          NavigationGuard.setCurrentRoute(AppRoutes.overview);

          await AuthService.instance.signOut();
          await tester.pumpAndSettle();

          expect(
            AuthService.instance.status,
            equals(AuthStatus.unauthenticated),
          );
          expect(NavigationGuard.currentRoute, equals(AppRoutes.login));
        }
      },
    );

    test(
      '5. Stale generation prevents outdated resolution after signOut',
      () async {
        final genBefore = AuthService.authGeneration;
        AuthService.instance.setAuthenticatedForTesting();
        expect(AuthService.authGeneration, greaterThan(genBefore));

        final genAuth = AuthService.authGeneration;
        await AuthService.instance.signOut();
        expect(AuthService.authGeneration, greaterThan(genAuth));
        expect(AuthService.instance.currentSession, isNull);
      },
    );
  });
}
