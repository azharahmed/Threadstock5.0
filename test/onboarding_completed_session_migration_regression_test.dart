import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/onboarding/domain/onboarding_completion_evaluator.dart';

void main() {
  group('Migration 025 Completed Session Regression Safety Tests', () {
    const testBusinessId = '4bb8bcfa-e0c7-45f9-8a77-e5a032cdb0e9';

    test(
      'Completed production session with team_setup_status defaulting to pending must remain complete and enter dashboard',
      () {
        // Simulates production session row:
        // status = 'complete', completed_at = '2026-10-11T23:24:51Z'
        // After Migration 025: team_setup_status defaults to 'pending'
        //
        // In evaluateBusiness:
        // if (sessionStatus == 'complete' && completedAt != null) { isTeamExplicitlyResolved = true; }
        const isTeamExplicitlyResolved = true;

        final progress = const OnboardingProgress(
          businessId: testBusinessId,
          businessName: 'ThreadStock Boutique',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: true,
          teamSetupStatus: 'pending', // Post-migration default
          isOnboardingCompleted: true,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 1,
          isBusinessSaved: true,
          isLocationSaved: true,
          isCommerceSaved: true,
          hasProducts: true,
          isTeamExplicitlyResolved: isTeamExplicitlyResolved,
        );

        // Assert that the completed session is NEVER reopened or blocked
        expect(eval.isLoginComplete, isTrue);
        expect(eval.isBusinessSaved, isTrue);
        expect(eval.isLocationSaved, isTrue);
        expect(eval.isCommerceSaved, isTrue);
        expect(eval.isInventoryResolved, isTrue);
        expect(eval.isTeamResolved, isTrue,
            reason: 'Historical completed sessions must retain resolved team milestone');
        expect(eval.completedMilestones, equals(6));
        expect(eval.percentage, equals(100));
        expect(eval.firstIncompleteStep, equals(7));
        expect(eval.firstIncompleteStepName, equals('Complete'));
        expect(eval.canEnterDashboard, isTrue);

        // Verify route resolution
        final targetRoute = AppBootstrapService.routeForStep(eval.firstIncompleteStep);
        expect(targetRoute, equals(AppRoutes.overview));
      },
    );

    test(
      'Completed session without explicit flag must still pass via isOnboardingCompleted fallback',
      () {
        // Even if isTeamExplicitlyResolved is false, if progress was completed, it must not regress
        final progress = const OnboardingProgress(
          businessId: testBusinessId,
          businessName: 'ThreadStock Boutique',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: 'pending',
          isOnboardingCompleted: true,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 1,
          isBusinessSaved: true,
          isLocationSaved: true,
          isCommerceSaved: true,
          hasProducts: true,
          isTeamExplicitlyResolved: false,
        );

        expect(eval.isTeamResolved, isTrue);
        expect(eval.canEnterDashboard, isTrue);
        expect(eval.percentage, equals(100));
        expect(eval.firstIncompleteStep, equals(7));
        expect(AppBootstrapService.routeForStep(eval.firstIncompleteStep), equals(AppRoutes.overview));
      },
    );

    test(
      'Fresh in-progress session with team_setup_status=pending is correctly held at Step 6 (Team)',
      () {
        final progress = const OnboardingProgress(
          businessId: testBusinessId,
          businessName: 'New Boutique',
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
          locationCount: 1,
          isBusinessSaved: true,
          isLocationSaved: true,
          isCommerceSaved: true,
          hasProducts: true,
          isTeamExplicitlyResolved: false,
        );

        expect(eval.isTeamResolved, isFalse);
        expect(eval.canEnterDashboard, isFalse);
        expect(eval.completedMilestones, equals(5));
        expect(eval.percentage, equals(83));
        expect(eval.firstIncompleteStep, equals(6));
        expect(eval.firstIncompleteStepName, equals('Team'));
        expect(AppBootstrapService.routeForStep(eval.firstIncompleteStep), equals(AppRoutes.onboardingTeam));
      },
    );

    test(
      'In-progress session resolving via skipped explicitly unlocks Overview',
      () {
        final progress = const OnboardingProgress(
          businessId: testBusinessId,
          businessName: 'Solo Boutique',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          inventoryStartMethod: 'manual',
          isTeamCompleted: false,
          teamSetupStatus: 'skipped',
          isOnboardingCompleted: false,
        );

        final eval = OnboardingCompletionEvaluator.evaluateFromProgress(
          progress: progress,
          locationCount: 1,
          isBusinessSaved: true,
          isLocationSaved: true,
          isCommerceSaved: true,
          hasProducts: true,
          isTeamExplicitlyResolved: true,
        );

        expect(eval.isTeamResolved, isTrue);
        expect(eval.canEnterDashboard, isTrue);
        expect(eval.percentage, equals(100));
        expect(eval.completedMilestones, equals(6));
        expect(eval.firstIncompleteStep, equals(7));
        expect(AppBootstrapService.routeForStep(eval.firstIncompleteStep), equals(AppRoutes.overview));
      },
    );
  });
}
