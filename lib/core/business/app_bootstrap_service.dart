import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/router/app_router.dart';
import '../auth/auth_bootstrap.dart';
import '../auth/auth_network_utils.dart';
import '../auth/auth_service.dart';
import '../auth/authorization_service.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import '../../features/onboarding/domain/onboarding_completion_evaluator.dart';
import '../../features/inventory/data/location_repository.dart';
import '../../features/inventory/domain/models/stock_location.dart';
import 'current_business_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum BootstrapStatus {
  authenticated,
  noBusiness,
  unauthenticated,
  networkUnavailable,
  sessionInvalid,
}

class BootstrapResult {
  final String initialRoute;
  final String? businessId;
  final bool isOnboardingCompleted;
  final int resumeStep;
  final BootstrapStatus status;
  final String? errorMessage;

  const BootstrapResult({
    required this.initialRoute,
    this.businessId,
    required this.isOnboardingCompleted,
    required this.resumeStep,
    this.status = BootstrapStatus.authenticated,
    this.errorMessage,
  });

  bool get isOnboardingComplete => isOnboardingCompleted;
  bool get isNetworkError => status == BootstrapStatus.networkUnavailable;
  bool get isUnauthenticated =>
      status == BootstrapStatus.unauthenticated ||
      status == BootstrapStatus.sessionInvalid;

  @override
  String toString() =>
      'BootstrapResult(initialRoute: $initialRoute, businessId: $businessId, isOnboardingCompleted: $isOnboardingCompleted, resumeStep: $resumeStep, status: $status)';
}

class AppBootstrapService {
  AppBootstrapService._();

  static bool _isBootstrapping = false;
  static bool _isBootstrapped = false;
  static BootstrapResult? _lastResult;
  static Future<BootstrapResult>? _inFlightBootstrap;

  static bool get isBootstrapped => _isBootstrapped;
  static bool get isBootstrapping => _isBootstrapping;
  static BootstrapResult? get lastResult => _lastResult;

  /// Clears bootstrap session state on sign-out.
  static void clearSession() {
    _isBootstrapped = false;
    _isBootstrapping = false;
    _lastResult = null;
    _inFlightBootstrap = null;
  }

  /// Synchronous reset method for logout.
  static void reset() => clearSession();

  @visibleForTesting
  static void resetForTesting() => clearSession();

  @visibleForTesting
  static void setLastResultForTesting(BootstrapResult? result) {
    _lastResult = result;
    if (result != null) {
      _isBootstrapped = true;
    }
  }

  @visibleForTesting
  static void setIsBootstrappingForTesting(bool val) {
    _isBootstrapping = val;
  }

  @visibleForTesting
  static void setInFlightBootstrapForTesting(Future<BootstrapResult>? future) {
    _inFlightBootstrap = future;
    _isBootstrapping = future != null;
  }

  static String routeForStep(int step) {
    switch (step) {
      case 0:
        return AppRoutes.onboardingWelcome;
      case 1:
      case 2:
        return AppRoutes.onboardingBusiness;
      case 3:
        return AppRoutes.onboardingLocation;
      case 4:
        return AppRoutes.onboardingCommerce;
      case 5:
        return AppRoutes.onboardingInventory;
      case 6:
        return AppRoutes.onboardingTeam;
      case 7:
      default:
        return AppRoutes.overview;
    }
  }

  /// Runs the full server-authoritative startup sequence.
  /// Uses single-flight Future so concurrent callers reuse the in-flight result.
  static Future<BootstrapResult> bootstrap({SupabaseClient? client}) {
    if (_inFlightBootstrap != null) {
      debugPrint('[AppBootstrapService] Reusing in-flight bootstrap Future.');
      return _inFlightBootstrap!;
    }

    _isBootstrapping = true;
    final future = _doBootstrap(client: client).whenComplete(() {
      _inFlightBootstrap = null;
      _isBootstrapping = false;
    });

    _inFlightBootstrap = future;
    return future;
  }

  static Future<BootstrapResult> _doBootstrap({SupabaseClient? client}) async {
    final sb =
        client ??
        (() {
          try {
            return Supabase.instance.client;
          } catch (_) {
            return null;
          }
        })();

    if (sb != null) {
      await AuthService.instance.initialize(overrideClient: sb);
    }

    // 1. Authoritative session validation (distinguishing network error vs invalid session)
    final validationResult = await AuthBootstrapService.validateSession(
      client: sb,
    );

    if (validationResult == AuthValidationResult.unauthenticated ||
        validationResult == AuthValidationResult.invalidSession) {
      debugPrint(
        '[AppBootstrapService] No active authenticated session. Routing to Login.',
      );
      debugPrint('[Router] destination=${AppRoutes.login}');
      final result = const BootstrapResult(
        initialRoute: AppRoutes.login,
        businessId: null,
        isOnboardingCompleted: false,
        resumeStep: 0,
        status: BootstrapStatus.unauthenticated,
      );
      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;
      return result;
    }

    if (validationResult == AuthValidationResult.networkError) {
      debugPrint(
        '[AppBootstrapService] Session validation blocked by network. Routing to connection error.',
      );
      debugPrint('[Router] destination=${AppRoutes.connectionError}');
      final result = const BootstrapResult(
        initialRoute: AppRoutes.connectionError,
        businessId: null,
        isOnboardingCompleted: false,
        resumeStep: 0,
        status: BootstrapStatus.networkUnavailable,
        errorMessage: 'Network unavailable during session validation',
      );
      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;
      return result;
    }

    final user = AuthService.instance.currentUser;
    if (user == null) {
      debugPrint(
        '[AppBootstrapService] No active authenticated session. Routing to Login.',
      );
      debugPrint('[Router] destination=${AppRoutes.login}');
      final result = const BootstrapResult(
        initialRoute: AppRoutes.login,
        businessId: null,
        isOnboardingCompleted: false,
        resumeStep: 0,
        status: BootstrapStatus.unauthenticated,
      );
      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;
      return result;
    }

    debugPrint('[AppBootstrapService] Authenticated user active: ${user.id}');

    // 2. Query businesses & determine current business using server-authoritative precedence
    final businessService = CurrentBusinessService.instance;
    String? resolvedBizId;
    try {
      resolvedBizId = await businessService.resolveCurrentBusinessId(
        forceRefresh: true,
      );
    } on BusinessResolutionNetworkException catch (e) {
      debugPrint('[AppBootstrapService] Business resolution network error: $e');
      debugPrint('[Router] destination=${AppRoutes.connectionError}');
      final result = BootstrapResult(
        initialRoute: AppRoutes.connectionError,
        businessId: null,
        isOnboardingCompleted: false,
        resumeStep: 0,
        status: BootstrapStatus.networkUnavailable,
        errorMessage: e.toString(),
      );
      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;
      return result;
    } catch (e) {
      if (AuthNetworkUtils.isNetworkError(e)) {
        debugPrint('[Bootstrap] businessResolution=network_error');
        debugPrint('[Router] destination=${AppRoutes.connectionError}');
        final result = BootstrapResult(
          initialRoute: AppRoutes.connectionError,
          businessId: null,
          isOnboardingCompleted: false,
          resumeStep: 0,
          status: BootstrapStatus.networkUnavailable,
          errorMessage: e.toString(),
        );
        _lastResult = result;
        _isBootstrapping = false;
        _isBootstrapped = true;
        return result;
      }
      rethrow;
    }

    // Genuinely successful query with ZERO accessible businesses -> route to onboarding
    if (resolvedBizId == null) {
      debugPrint(
        '[AppBootstrapService] No accessible businesses found. Routing to onboarding.',
      );
      debugPrint('[Router] destination=${AppRoutes.onboarding}');
      final result = const BootstrapResult(
        initialRoute: AppRoutes.onboarding,
        businessId: null,
        isOnboardingCompleted: false,
        resumeStep: 1,
        status: BootstrapStatus.noBusiness,
      );
      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;
      return result;
    }

    debugPrint(
      '[AppBootstrapService] Resolved active business: $resolvedBizId',
    );

    final locationActor = AuthService.authGeneration;
    bool isCurrentLocationScope() =>
        locationActor == AuthService.authGeneration &&
        user.id == AuthService.instance.currentUser?.id &&
        resolvedBizId == businessService.currentBusinessId;
    if (isCurrentLocationScope()) businessService.clearOperationalLocation();

    // Refresh application authorization context
    try {
      await AuthorizationService.instance.refreshAuthorization(
        businessId: resolvedBizId,
        overrideClient: sb,
      );
    } catch (e) {
      if (AuthNetworkUtils.isNetworkError(e)) {
        debugPrint(
          '[AppBootstrapService] Authorization refresh network error: $e',
        );
        debugPrint('[Router] destination=${AppRoutes.connectionError}');
        final result = BootstrapResult(
          initialRoute: AppRoutes.connectionError,
          businessId: resolvedBizId,
          isOnboardingCompleted: false,
          resumeStep: 0,
          status: BootstrapStatus.networkUnavailable,
          errorMessage: e.toString(),
        );
        _lastResult = result;
        _isBootstrapping = false;
        _isBootstrapped = true;
        return result;
      }
    }

    List<StockLocation> locations = const [];
    try {
      locations = await LocationRepository(
        client: sb,
      ).getLocations(businessId: resolvedBizId, requireFresh: sb != null);
    } catch (error, stackTrace) {
      // The shell distinguishes an unavailable location read from a verified empty result.
      AppLogger.swallowed('AppBootstrapService', 'Handled exception in LocationRepository', error, stackTrace);
    }
    if (!isCurrentLocationScope()) {
      return const BootstrapResult(
        initialRoute: AppRoutes.connectionError,
        isOnboardingCompleted: false,
        resumeStep: 0,
        status: BootstrapStatus.sessionInvalid,
        errorMessage: 'Workspace context changed during loading.',
      );
    }

    // 3. Authoritative onboarding status evaluation (READ-ONLY)
    try {
      OnboardingEvaluation? evaluation;
      if (sb != null) {
        evaluation = await OnboardingCompletionEvaluator(
          client: sb,
        ).evaluateOnboardingState(resolvedBizId);
      }
      final progress = await OnboardingRepository.instance
          .loadProgressForBusiness(resolvedBizId);

      if (isCurrentLocationScope()) {
        // The progress loader can restore preferences. Validate them before
        // publishing the operational location for this workspace.
        final allowed = businessService.authorizedLocations(
          resolvedBizId,
          locations,
        );
        final selected = businessService.resolveOperationalLocation(
          resolvedBizId,
          allowed,
        );
        if (selected == null) {
          businessService.clearOperationalLocation();
        } else {
          businessService.setSelectedLocation(selected);
        }
      }

      // 4. Route appropriately based on authoritative evaluation
      // COMPLETED STATUS WINS:
      // If onboarding is complete in database (status == 'complete', completed_at != null)
      // or evaluation confirms canEnterDashboard, route directly to /overview.
      final bool isCompleted =
          (evaluation?.canEnterDashboard ?? false) || progress.isOnboardingCompleted;
      final String targetRoute;
      final int effectiveStep;

      if (isCompleted) {
        targetRoute = AppRoutes.overview;
        effectiveStep = 7;
        debugPrint(
          '[AppBootstrapService] Business $resolvedBizId onboarding is COMPLETE -> Overview.',
        );
        debugPrint('[Router] destination=${AppRoutes.overview}');
      } else {
        effectiveStep = evaluation?.firstIncompleteStep ?? progress.firstIncompleteStep;
        targetRoute = routeForStep(effectiveStep);
        debugPrint(
          '[AppBootstrapService] Business $resolvedBizId onboarding IN-PROGRESS -> Step $effectiveStep ($targetRoute).',
        );
        debugPrint('[Router] destination=$targetRoute');
      }

      final result = BootstrapResult(
        initialRoute: targetRoute,
        businessId: resolvedBizId,
        isOnboardingCompleted: isCompleted,
        resumeStep: effectiveStep,
        status: BootstrapStatus.authenticated,
      );

      _lastResult = result;
      _isBootstrapping = false;
      _isBootstrapped = true;

      final currentBizName =
          businessService.currentBusiness?.legalName ??
          progress.businessName ??
          'Unknown';
      debugPrint(
        '[Bootstrap Diagnostics]\n'
        'authUser: ${user.id}\n'
        'currentBusiness:\n$resolvedBizId\n\n'
        'businessName:\n$currentBizName\n\n'
        'onboarding:\n${isCompleted ? "complete" : "in_progress"}\n\n'
        'currentStep:\n$effectiveStep\n\n'
        'route:\n$targetRoute',
      );

      return result;
    } catch (e) {
      if (AuthNetworkUtils.isNetworkError(e)) {
        debugPrint(
          '[AppBootstrapService] Onboarding evaluation network error: $e',
        );
        debugPrint('[Router] destination=${AppRoutes.connectionError}');
        final result = BootstrapResult(
          initialRoute: AppRoutes.connectionError,
          businessId: resolvedBizId,
          isOnboardingCompleted: false,
          resumeStep: 0,
          status: BootstrapStatus.networkUnavailable,
          errorMessage: e.toString(),
        );
        _lastResult = result;
        _isBootstrapping = false;
        _isBootstrapped = true;
        return result;
      }
      rethrow;
    }
  }
}
