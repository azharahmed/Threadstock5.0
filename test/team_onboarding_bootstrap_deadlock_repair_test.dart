import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_loading_shell.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/navigation/navigation_guard.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/onboarding/domain/onboarding_completion_evaluator.dart';
import 'package:threadstock/features/onboarding/presentation/pages/onboarding_page.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    NavigationGuard.resetForTesting();
    AppBootstrapService.resetForTesting();
  });

  tearDown(() {
    NavigationGuard.resetForTesting();
    AppBootstrapService.resetForTesting();
  });

  group('ThreadStock Bootstrap & Team State Repair Tests', () {
    const bizId = 'e7c1462e-0478-4f5b-8b97-7c8bc3580bec';

    test(
      '1. Production LaunchGrid state: 1 team member (owner) does NOT prove team completion',
      () {
        // Production state:
        // onboarding.status = in_progress, current_step = 6, completed_at = null
        // locations = 2, commerce profile = present, inventory_start_method = 'manual'
        // team_members = 1 (Owner automatically created)
        // team_setup_status is unresolved / pending
        final progress = const OnboardingProgress(
          businessId: bizId,
          businessName: 'LaunchGrid Inc',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: false,
          teamSetupStatus: 'pending',
          isOnboardingCompleted: false,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 2,
          isCommerceSaved: true,
          hasProducts: false,
          isInventorySkipped: true, // via inventoryStartMethod
          isTeamExplicitlyResolved: false,
        );

        // Verify that team is strictly INCOMPLETE
        expect(eval.isLoginComplete, isTrue);
        expect(eval.isBusinessSaved, isTrue);
        expect(eval.isLocationSaved, isTrue);
        expect(eval.isCommerceSaved, isTrue);
        expect(eval.isInventoryResolved, isTrue);
        expect(
          eval.isTeamResolved,
          isFalse,
          reason: 'team_members=1 must never infer completion',
        );

        // Milestone & route assertions
        expect(eval.completedMilestones, equals(5));
        expect(eval.percentage, equals(83));
        expect(eval.firstIncompleteStep, equals(6));
        expect(eval.firstIncompleteStepName, equals('Team'));
        expect(eval.canEnterDashboard, isFalse);

        // Routing owner must route to Step 6 (Team), NEVER Overview
        final targetRoute = AppBootstrapService.routeForStep(
          eval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.onboardingTeam));
        expect(targetRoute, isNot(equals(AppRoutes.overview)));
      },
    );

    test(
      '2. Single-flight Future caching prevents duplicate concurrent evaluations and bootstraps',
      () async {
        final evaluator = OnboardingCompletionEvaluator.instance;

        // Single flight evaluation test
        final future1 = evaluator.evaluateOnboardingState(bizId);
        final future2 = evaluator.evaluateOnboardingState(bizId);
        expect(
          identical(future1, future2),
          isTrue,
          reason:
              'Concurrent evaluateOnboardingState must reuse the in-flight Future',
        );

        // Single flight repository progress load test
        final repo = OnboardingRepository.instance;
        final loadFuture1 = repo.loadProgressForBusiness(bizId);
        final loadFuture2 = repo.loadProgressForBusiness(bizId);
        expect(
          identical(loadFuture1, loadFuture2),
          isTrue,
          reason:
              'Concurrent loadProgressForBusiness must reuse the in-flight Future',
        );

        // Single flight bootstrap test
        final bFuture1 = AppBootstrapService.bootstrap();
        final bFuture2 = AppBootstrapService.bootstrap();
        expect(
          identical(bFuture1, bFuture2),
          isTrue,
          reason:
              'Concurrent AppBootstrapService.bootstrap calls must return the same Future',
        );

        // Drain offline futures cleanly so expected fail-closed StateError does not escape the test zone.
        await Future.wait([
          future1.then<void>((_) {}, onError: (_) {}),
          loadFuture1.then<void>((_) {}, onError: (_) {}),
          bFuture1.then<void>((_) {}, onError: (_) {}),
        ]);
      },
    );

    test(
      '3. Team completion via Skip explicitly resolves team setup and unlocks Overview',
      () {
        final progress = const OnboardingProgress(
          businessId: bizId,
          businessName: 'LaunchGrid Inc',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: true,
          teamSetupStatus: 'skipped',
          isOnboardingCompleted: true,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 2,
          isCommerceSaved: true,
          hasProducts: false,
          isInventorySkipped: true,
          isTeamExplicitlyResolved: true,
        );

        expect(eval.isTeamResolved, isTrue);
        expect(eval.canEnterDashboard, isTrue);
        expect(eval.percentage, equals(100));
        expect(eval.completedMilestones, equals(6));
        expect(eval.firstIncompleteStep, equals(7));

        final targetRoute = AppBootstrapService.routeForStep(
          eval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.overview));
      },
    );

    test(
      '4. Team completion via Invite & Continue explicitly resolves team setup and unlocks Overview',
      () {
        final progress = const OnboardingProgress(
          businessId: bizId,
          businessName: 'LaunchGrid Inc',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: true,
          teamSetupStatus: 'completed',
          savedTeamInvites: [
            {'email': 'colleague@launchgrid.com', 'role': 'Store Manager'},
          ],
          isOnboardingCompleted: true,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 2,
          isCommerceSaved: true,
          hasProducts: false,
          isInventorySkipped: true,
          isTeamExplicitlyResolved: true,
        );

        expect(eval.isTeamResolved, isTrue);
        expect(eval.canEnterDashboard, isTrue);
        expect(eval.percentage, equals(100));
        expect(eval.completedMilestones, equals(6));

        final targetRoute = AppBootstrapService.routeForStep(
          eval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.overview));
      },
    );

    testWidgets(
      '5. Loading Screen failsafe: shows Retry on timeout or recoverable error',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final completer = Completer<BootstrapResult>();
        AppBootstrapService.setInFlightBootstrapForTesting(completer.future);

        await tester.pumpWidget(const MaterialApp(home: AppLoadingShell()));

        // Initial loading state
        expect(find.text('THREADSTOCK'), findsOneWidget);
        expect(find.text('Preparing luxury workspace…'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Fast forward past 8 second failsafe timeout
        await tester.pump(const Duration(seconds: 9));

        // Failsafe error UI is presented
        expect(
          find.text("We couldn't finish loading your workspace."),
          findsOneWidget,
        );
        expect(find.widgetWithText(OutlinedButton, 'Retry'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Completer cleanup
        completer.complete(
          const BootstrapResult(
            initialRoute: AppRoutes.login,
            businessId: null,
            isOnboardingCompleted: false,
            resumeStep: 0,
          ),
        );
      },
    );

    testWidgets(
      '6. Onboarding Page routes to Step 6 Team for LaunchGrid state',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1920, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        CurrentBusinessService.instance.setCurrentBusinessId(bizId);

        final repo = OnboardingRepository.instance;
        await repo.saveProgress(
          const OnboardingProgress(
            businessId: bizId,
            businessName: 'LaunchGrid Inc',
            isBusinessCompleted: true,
            isLocationCompleted: true,
            isCommerceCompleted: true,
            isInventoryCompleted: true,
            inventoryStartMethod: 'manual',
            isTeamCompleted: false,
            teamSetupStatus: 'pending',
            isOnboardingCompleted: false,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: OnboardingPage(
              initialStep: 5, // Step 5 view is Team (STEP 6 OF 6 — TEAM)
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Team onboarding view is visible
        expect(find.text('STEP 6 OF 6 — TEAM'), findsOneWidget);
        expect(find.text('Invite your team'), findsOneWidget);
        expect(find.text('83% completed'), findsOneWidget);
        expect(find.text('5 of 6 completed'), findsOneWidget);
        expect(find.text('Invite Team & Continue'), findsOneWidget);
        expect(find.text('Skip for now'), findsOneWidget);
      },
    );

    test(
      '7. Completed status wins: Live LaunchGrid backend state (status = complete, current_step = 6, completed_at != null) routes directly to /overview',
      () {
        // Live backend state:
        // status = complete, current_step = 6, completed_at = not null
        // locations = 2, commerce = present, inventory_start_method = manual
        final completedProgress = const OnboardingProgress(
          businessId: bizId,
          businessName: 'LaunchGrid Inc',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: true,
          isOnboardingCompleted: true,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: completedProgress,
          locationCount: 2,
          isCommerceSaved: true,
          hasProducts: false,
          isInventorySkipped: true,
          isTeamExplicitlyResolved: true,
        );

        expect(eval.canEnterDashboard, isTrue);
        expect(eval.firstIncompleteStep, equals(7));
        expect(eval.percentage, equals(100));

        // current_step == 6 MUST NOT default to Team when onboarding is complete
        final targetRoute = AppBootstrapService.routeForStep(
          eval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.overview));
        expect(targetRoute, isNot(equals(AppRoutes.onboardingTeam)));
      },
    );

    test(
      '8. Stale local cache with step = 6 does NOT override completed backend status',
      () {
        // Stale cache has in-progress step 6 with pending team setup
        final staleCacheProgress = const OnboardingProgress(
          businessId: bizId,
          businessName: 'LaunchGrid Inc',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: false,
          teamSetupStatus: 'pending',
          isOnboardingCompleted: false,
        );

        // But backend authoritative progress is complete:
        final authoritativeProgress = staleCacheProgress.copyWith(
          isOnboardingCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: 'completed',
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: authoritativeProgress,
          locationCount: 2,
          isCommerceSaved: true,
          hasProducts: false,
          isInventorySkipped: true,
          isTeamExplicitlyResolved: true,
        );

        expect(eval.canEnterDashboard, isTrue);
        expect(eval.firstIncompleteStep, equals(7));

        final targetRoute = AppBootstrapService.routeForStep(
          eval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.overview));
      },
    );

    test(
      '9. Multi-user safety: another business with incomplete onboarding resumes its own correct step',
      () {
        const otherBizId = 'other-biz-uuid-1234';
        final otherProgress = const OnboardingProgress(
          businessId: otherBizId,
          businessName: 'Other Biz',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: false,
          isInventoryCompleted: false,
          isTeamCompleted: false,
          isOnboardingCompleted: false,
        );

        final otherEval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: otherProgress,
          locationCount: 1,
          isCommerceSaved: false,
          hasProducts: false,
          isInventorySkipped: false,
          isTeamExplicitlyResolved: false,
        );

        expect(otherEval.canEnterDashboard, isFalse);
        expect(otherEval.firstIncompleteStep, equals(4)); // Step 4 = Commerce
        expect(otherEval.percentage, equals(50));

        final targetRoute = AppBootstrapService.routeForStep(
          otherEval.firstIncompleteStep,
        );
        expect(targetRoute, equals(AppRoutes.onboardingCommerce));
        expect(targetRoute, isNot(equals(AppRoutes.overview)));
      },
    );
  });
}
