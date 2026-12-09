import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/auth/presentation/pages/accept_invitation_page.dart';
import 'package:threadstock/features/auth/presentation/pages/login_page.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/onboarding/presentation/pages/onboarding_page.dart';

class _StubOnboardingRepository extends OnboardingRepository {
  _StubOnboardingRepository(this._progress);

  final OnboardingProgress _progress;

  @override
  OnboardingProgress get currentProgress => _progress;
}

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    AppRouter.setAuthOverrideForTesting(null);
    AppRouter.setRepositoryForTesting(null);
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
  });

  tearDown(() {
    AppRouter.setAuthOverrideForTesting(null);
    AppRouter.setRepositoryForTesting(null);
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
  });

  Widget buildTarget(RouteSettings settings, WidgetTester tester) {
    final route = AppRouter.onGenerateRoute(settings);
    expect(route, isA<MaterialPageRoute<dynamic>>());
    late Widget built;
    return MaterialApp(
      home: Builder(
        builder: (context) {
          built = (route as MaterialPageRoute<dynamic>).builder(context);
          return built;
        },
      ),
    );
  }

  testWidgets(
    'signed-in recipient without a workspace routes to AcceptInvitationPage with token',
    (tester) async {
      const token = 'test-invite-token-no-workspace';
      AppRouter.setAuthOverrideForTesting(true);
      // No _testRepository and no bootstrap/business: mimics a newly signed-in
      // invitee who has no workspace yet.
      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.acceptInvite, arguments: token),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());

      Widget? resolved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolved = (route as MaterialPageRoute<dynamic>).builder(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, isA<AcceptInvitationPage>());
      expect((resolved as AcceptInvitationPage).initialToken, token);
    },
  );

  testWidgets(
    'signed-in user with completed workspace routes to AcceptInvitationPage with token',
    (tester) async {
      const token = 'test-invite-token-existing-workspace';
      AppRouter.setAuthOverrideForTesting(true);
      AppRouter.setRepositoryForTesting(
        _StubOnboardingRepository(
          const OnboardingProgress(
            isOnboardingCompleted: true,
            isBusinessCompleted: true,
            isLocationCompleted: true,
          ),
        ),
      );

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.acceptInvite, arguments: token),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());

      Widget? resolved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolved = (route as MaterialPageRoute<dynamic>).builder(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, isA<AcceptInvitationPage>());
      expect((resolved as AcceptInvitationPage).initialToken, token);
    },
  );

  testWidgets(
    'signed-in recipient supports /invite/accept?token=... query parameter',
    (tester) async {
      const token = 'query-param-invite-token';
      AppRouter.setAuthOverrideForTesting(true);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: '${AppRoutes.acceptInvite}?token=$token'),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());

      Widget? resolved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolved = (route as MaterialPageRoute<dynamic>).builder(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, isA<AcceptInvitationPage>());
      expect((resolved as AcceptInvitationPage).initialToken, token);
    },
  );

  testWidgets(
    'signed-out recipient preserves AcceptInvitationPage route with token',
    (tester) async {
      const token = 'signed-out-invite-token';
      AppRouter.setAuthOverrideForTesting(false);

      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.acceptInvite, arguments: token),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());

      Widget? resolved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolved = (route as MaterialPageRoute<dynamic>).builder(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved, isA<AcceptInvitationPage>());
      expect((resolved as AcceptInvitationPage).initialToken, token);
    },
  );

  testWidgets(
    'access guards on other routes remain preserved for signed-out and incomplete users',
    (tester) async {
      // 1. Signed-out user attempting protected /overview -> LoginPage
      AppRouter.setAuthOverrideForTesting(false);
      await tester.pumpWidget(
        buildTarget(const RouteSettings(name: AppRoutes.overview), tester),
      );
      expect(find.byType(LoginPage), findsOneWidget);

      // 2. Signed-in user with incomplete onboarding attempting /overview -> OnboardingPage
      AppRouter.setAuthOverrideForTesting(true);
      AppRouter.setRepositoryForTesting(
        _StubOnboardingRepository(const OnboardingProgress()),
      );
      final onboardingRoute = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      Widget? onboardingResolved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              onboardingResolved =
                  (onboardingRoute as MaterialPageRoute<dynamic>).builder(
                    context,
                  );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(onboardingResolved, isA<OnboardingPage>());
      expect(onboardingResolved, isNot(isA<AppShell>()));
    },
  );

  testWidgets(
    'pre-bootstrap loading shell does not claim target route name so redirect to /overview is not suppressed',
    (tester) async {
      AppRouter.setAuthOverrideForTesting(true);
      final route = AppRouter.onGenerateRoute(
        const RouteSettings(name: AppRoutes.overview),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());
      expect(route.settings.name, isNot(AppRoutes.overview));
    },
  );
}
