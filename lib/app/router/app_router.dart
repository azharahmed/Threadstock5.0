import 'package:flutter/material.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/authorization_service.dart';
import '../../core/business/current_business_service.dart';
import '../../core/config/app_preferences_service.dart';
import '../../features/ai_studio/presentation/pages/ai_studio_page.dart';
import '../../features/auth/presentation/pages/accept_invitation_page.dart';
import '../../features/auth/presentation/pages/check_email_page.dart';
import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/signup_page.dart';
import '../../features/automations/presentation/pages/automations_page.dart';
import '../../features/insights/presentation/pages/insights_page.dart';
import '../../features/inventory/presentation/pages/inventory_page.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import '../../features/onboarding/domain/models/onboarding_progress.dart';
import '../../features/onboarding/presentation/pages/onboarding_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/sales/presentation/pages/sales_page.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/transfers/presentation/pages/transfers_page.dart';
import '../../core/business/app_bootstrap_service.dart';
import '../shell/app_loading_shell.dart';
import '../shell/app_shell.dart';
import '../shell/connection_error_page.dart';

class AppRoutes {
  // Public Authentication Routes
  static const login = '/login';
  static const signup = '/signup';
  static const forgotPassword = '/forgot-password';
  static const checkEmail = '/auth/check-email';
  static const acceptInvite = '/invite/accept';
  static const connectionError = '/connection-error';

  // Onboarding Routes
  static const onboarding = '/onboarding';
  static const onboardingWelcome = '/onboarding/welcome';
  static const onboardingBusiness = '/onboarding/business';
  static const onboardingLocation = '/onboarding/location';
  static const onboardingCommerce = '/onboarding/commerce';
  static const onboardingInventory = '/onboarding/inventory';
  static const onboardingTeam = '/onboarding/team';
  static const onboardingComplete = '/onboarding/complete';

  // Protected Dashboard & Core Feature Routes
  static const overview = '/overview';
  static const inventory = '/inventory';
  static const damagedStock = '/inventory/damaged-stock';
  static const ageing = '/inventory/ageing';
  static const sales = '/sales';
  static const customers = '/customers';
  static const purchasing = '/purchasing';
  static const transfers = '/transfers';
  static const aiStudio = '/ai';
  static const automations = '/automations';
  static const insights = '/insights';
  static const settings = '/settings';
  static const team = '/team';
  static const profile = '/profile';

  static const List<String> publicRoutes = [
    login,
    signup,
    forgotPassword,
    checkEmail,
    acceptInvite,
    connectionError,
  ];
}

class AppRouter {
  static OnboardingRepository? _testRepository;
  static bool? _testAuthOverride;

  @visibleForTesting
  static void setRepositoryForTesting(OnboardingRepository? repo) {
    _testRepository = repo;
  }

  @visibleForTesting
  static void setAuthOverrideForTesting(bool? isAuthed) {
    _testAuthOverride = isAuthed;
  }

  static bool? get authOverrideForTesting => _testAuthOverride;

  static OnboardingRepository get _activeRepository =>
      _testRepository ?? OnboardingRepository.instance;

  static bool get _isUserAuthenticated {
    if (_testAuthOverride != null) return _testAuthOverride!;
    if (AuthService.instance.status == AuthStatus.unauthenticated ||
        AuthService.instance.status == AuthStatus.sessionInvalid) {
      return false;
    }

    // Authoritative shared session-access check:
    // Requires non-null unexpired session matching the authenticated user.
    // Under networkUnavailable, preserves access ONLY if previously validated.
    if (AuthService.instance.hasValidSessionAccess) {
      return true;
    }

    // Do NOT grant access merely because a cached user exists in localStorage
    // while session is unauthenticated, expired, or pending validation.
    if (_testRepository != null) return true;
    return false;
  }

  @visibleForTesting
  static bool get isUserAuthenticated => _isUserAuthenticated;

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final repository = _activeRepository;
    final isAuthed = _isUserAuthenticated;
    final routeName = settings.name ?? AppRoutes.login;

    if (routeName == AppRoutes.connectionError) {
      return MaterialPageRoute(
        settings: settings,
        builder: (_) => const ConnectionErrorPage(),
      );
    }

    final parsedUri = Uri.tryParse(routeName);
    if (routeName == AppRoutes.acceptInvite ||
        parsedUri?.path == AppRoutes.acceptInvite) {
      final argToken = settings.arguments is String
          ? settings.arguments as String
          : null;
      final queryToken = parsedUri?.queryParameters['token'];
      final token = (argToken != null && argToken.isNotEmpty)
          ? argToken
          : (queryToken != null && queryToken.isNotEmpty ? queryToken : null);
      return MaterialPageRoute(
        settings: settings,
        builder: (_) => AcceptInvitationPage(initialToken: token),
      );
    }

    // 1. PUBLIC ROUTES (for unauthenticated users)
    if (!isAuthed) {
      if (routeName == AppRoutes.login) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const LoginPage(),
        );
      }

      if (routeName == AppRoutes.signup) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const SignupPage(),
        );
      }

      if (routeName == AppRoutes.forgotPassword) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const ForgotPasswordPage(),
        );
      }

      if (routeName == AppRoutes.checkEmail) {
        final emailArg = settings.arguments as String?;
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => CheckEmailPage(email: emailArg),
        );
      }

      // Any other route requires an active authenticated session
      return MaterialPageRoute(
        settings: const RouteSettings(name: AppRoutes.login),
        builder: (_) => const LoginPage(),
      );
    }

    // 2. AUTHENTICATED USER: BOOTSTRAP ORDER GUARD
    // Requirement 1: The app must NOT render an onboarding page until authoritative
    // bootstrap is finished. Show splash/loading shell while bootstrap is in progress.
    if (_testRepository == null &&
        (!AppBootstrapService.isBootstrapped ||
            AppBootstrapService.isBootstrapping)) {
      return MaterialPageRoute(
        settings: RouteSettings(name: '/loading', arguments: settings.arguments),
        builder: (_) => AppLoadingShell(targetRoute: routeName),
      );
    }

    // 3. AUTHORITATIVE COMPLETION RESOLUTION
    final rawProgress = repository.currentProgress;
    final activeBizId =
        CurrentBusinessService.instance.currentBusinessId ??
        AppPreferencesService.instance.currentBusinessId;
    final progressIsForActiveBusiness =
        activeBizId == null ||
        activeBizId.isEmpty ||
        rawProgress.businessId == null ||
        rawProgress.businessId!.isEmpty ||
        rawProgress.businessId == activeBizId;
    var progress = progressIsForActiveBusiness
        ? rawProgress
        : const OnboardingProgress();

    if (!progress.isOnboardingCompleted &&
        activeBizId != null &&
        activeBizId.isNotEmpty &&
        _testRepository == null) {
      final cached = repository.loadProgressSync();
      if (cached.businessId == activeBizId && cached.isOnboardingCompleted) {
        progress = cached;
      }
    }

    // Database status is authoritative: status == 'complete' wins over stale local state.
    // However, location is MANDATORY: a business with completed business profile but
    // missing location MUST NOT enter the dashboard.
    final bool isLocationMissing =
        progress.isBusinessCompleted && !progress.isLocationCompleted;
    final isBusinessComplete =
        !isLocationMissing &&
        (progress.isOnboardingCompleted ||
            (_testRepository == null &&
                activeBizId != null &&
                activeBizId.isNotEmpty &&
                repository.isBusinessComplete(activeBizId)) ||
            (AppBootstrapService.lastResult != null &&
                AppBootstrapService.lastResult!.businessId == activeBizId &&
                AppBootstrapService.lastResult!.isOnboardingComplete));

    if (isBusinessComplete && !progress.isOnboardingCompleted) {
      progress = progress.copyWith(
        isOnboardingCompleted: true,
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: true,
        isInventoryCompleted: true,
        isTeamCompleted: true,
      );
    }

    // 4. ROUTER GUARD FOR ALL ONBOARDING ROUTES
    // Requirement 4: If user directly reaches ANY onboarding route and current business
    // status is complete, redirect/replace to /overview BEFORE rendering onboarding page.
    final isOnboardingRoute =
        routeName == AppRoutes.onboarding ||
        routeName == AppRoutes.onboardingWelcome ||
        routeName == AppRoutes.onboardingBusiness ||
        routeName == AppRoutes.onboardingLocation ||
        routeName == AppRoutes.onboardingCommerce ||
        routeName == AppRoutes.onboardingInventory ||
        routeName == AppRoutes.onboardingTeam ||
        routeName == AppRoutes.onboardingComplete;

    if (isOnboardingRoute && isBusinessComplete) {
      return MaterialPageRoute(
        settings: const RouteSettings(name: AppRoutes.overview),
        builder: (_) => const AppShell(),
      );
    }

    // Authenticated user landing on login/signup
    if (routeName == AppRoutes.login || routeName == AppRoutes.signup) {
      if (isBusinessComplete) {
        return MaterialPageRoute(
          settings: const RouteSettings(name: AppRoutes.overview),
          builder: (_) => const AppShell(),
        );
      } else {
        final resumeStep = progress.firstIncompleteStep;
        return MaterialPageRoute(
          settings: RouteSettings(name: _routeForStep(resumeStep)),
          builder: (_) => OnboardingPage(
            initialStep: _milestoneToViewStep(resumeStep),
            repository: repository,
          ),
        );
      }
    }

    // Onboarding step router guard
    MaterialPageRoute<dynamic> guardedOnboardingStep(int targetStep) {
      if (isBusinessComplete) {
        return MaterialPageRoute(
          settings: const RouteSettings(name: AppRoutes.overview),
          builder: (_) => const AppShell(),
        );
      }
      if (!progress.isStepAccessible(targetStep)) {
        final fallbackStep = progress.firstIncompleteStep;
        return MaterialPageRoute(
          settings: RouteSettings(
            name: _routeForStep(fallbackStep),
            arguments: settings.arguments,
          ),
          builder: (_) => OnboardingPage(
            initialStep: _milestoneToViewStep(fallbackStep),
            repository: repository,
            enforceStepPrerequisites: true,
          ),
        );
      }

      return MaterialPageRoute(
        settings: settings,
        builder: (_) => OnboardingPage(
          initialStep: targetStep,
          repository: repository,
          enforceStepPrerequisites: true,
        ),
      );
    }

    switch (routeName) {
      case AppRoutes.onboardingWelcome:
        if (isBusinessComplete) {
          return MaterialPageRoute(
            settings: const RouteSettings(name: AppRoutes.overview),
            builder: (_) => const AppShell(),
          );
        }
        return MaterialPageRoute(
          settings: settings,
          builder: (_) =>
              OnboardingPage(initialStep: 0, repository: repository),
        );

      case AppRoutes.onboarding:
        if (isBusinessComplete) {
          return MaterialPageRoute(
            settings: const RouteSettings(name: AppRoutes.overview),
            builder: (_) => const AppShell(),
          );
        }
        final resumeStep = progress.firstIncompleteStep;
        if (resumeStep > 2) {
          return MaterialPageRoute(
            settings: RouteSettings(name: _routeForStep(resumeStep)),
            builder: (_) => OnboardingPage(
              initialStep: _milestoneToViewStep(resumeStep),
              repository: repository,
            ),
          );
        }
        return MaterialPageRoute(
          settings: settings,
          builder: (_) =>
              OnboardingPage(initialStep: 0, repository: repository),
        );

      case AppRoutes.onboardingBusiness:
        return guardedOnboardingStep(1);

      case AppRoutes.onboardingLocation:
        return guardedOnboardingStep(2);

      case AppRoutes.onboardingCommerce:
        return guardedOnboardingStep(3);

      case AppRoutes.onboardingInventory:
        return guardedOnboardingStep(4);

      case AppRoutes.onboardingTeam:
        return guardedOnboardingStep(5);

      case AppRoutes.onboardingComplete:
        return guardedOnboardingStep(6);

      // 5. PROTECTED APP SHELL & DASHBOARD
      case AppRoutes.overview:
      case '/':
      case AppRoutes.inventory:
      case AppRoutes.sales:
      case AppRoutes.customers:
      case AppRoutes.purchasing:
      case AppRoutes.transfers:
      case AppRoutes.aiStudio:
      case AppRoutes.automations:
      case AppRoutes.insights:
      case AppRoutes.team:
      case AppRoutes.settings:
      case AppRoutes.profile:
      default:
        // Guard: merchant must complete onboarding before reaching dashboard
        if (!isBusinessComplete) {
          // Requirement 7: Never default to onboarding with unknown/loading state
          if (activeBizId == null && _testRepository == null) {
            return MaterialPageRoute(
              settings: RouteSettings(
                name: '/loading',
                arguments: settings.arguments,
              ),
              builder: (_) => AppLoadingShell(targetRoute: routeName),
            );
          }
          final firstIncomplete = progress.firstIncompleteStep;
          return MaterialPageRoute(
            settings: RouteSettings(name: _routeForStep(firstIncomplete)),
            builder: (_) => OnboardingPage(
              initialStep: _milestoneToViewStep(firstIncomplete),
              repository: repository,
            ),
          );
        }

        final auth = AuthorizationService.instance;

        if (routeName == AppRoutes.damagedStock ||
            routeName.startsWith('${AppRoutes.damagedStock}/')) {
          if (!auth.can('inventory.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const AppShell(
              initialIndex: 1,
              currentRoute: AppRoutes.damagedStock,
            ),
          );
        }
        if (routeName == AppRoutes.ageing ||
            routeName.startsWith('${AppRoutes.ageing}/')) {
          if (!auth.can('inventory.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) =>
                const AppShell(initialIndex: 1, currentRoute: AppRoutes.ageing),
          );
        }
        if (routeName == AppRoutes.inventory) {
          if (!auth.can('inventory.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const InventoryPage(),
          );
        }
        if (routeName == AppRoutes.sales) {
          if (!auth.can('sales.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const SalesPage(),
          );
        }
        if (routeName.startsWith('/sale/') || routeName.startsWith('/sales/')) {
          final saleId = routeName
              .replaceFirst(RegExp(r'^/sales?/'), '')
              .trim();
          if (saleId.isNotEmpty) {
            if (!auth.can('sales.view')) {
              return MaterialPageRoute(
                settings: const RouteSettings(name: AppRoutes.overview),
                builder: (_) => const AppShell(initialIndex: 0),
              );
            }
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => SalesPage(
                initialMode: SalesPageMode.saleDetail,
                initialSaleId: saleId,
              ),
            );
          }
        }
        if (routeName == AppRoutes.customers) {
          if (!auth.can('customers.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const AppShell(initialIndex: 15),
          );
        }
        if (routeName == AppRoutes.purchasing ||
            routeName.startsWith('${AppRoutes.purchasing}/') ||
            routeName.startsWith('${AppRoutes.purchasing}?')) {
          if (!auth.can('purchasing.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => AppShell(initialIndex: 3, currentRoute: routeName),
          );
        }
        if (routeName == AppRoutes.transfers) {
          if (!auth.can('transfers.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const TransfersPage(),
          );
        }
        if (routeName == AppRoutes.aiStudio) {
          if (!auth.can('insights.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const AiStudioPage(),
          );
        }
        if (routeName == AppRoutes.automations) {
          if (!auth.can('settings.manage')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const AutomationsPage(),
          );
        }
        if (routeName == AppRoutes.insights) {
          if (!auth.can('insights.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const InsightsPage(),
          );
        }
        if (routeName == AppRoutes.team) {
          if (!auth.can('team.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const AppShell(initialIndex: 16),
          );
        }
        if (routeName == AppRoutes.settings) {
          if (!auth.can('settings.view')) {
            return MaterialPageRoute(
              settings: const RouteSettings(name: AppRoutes.overview),
              builder: (_) => const AppShell(initialIndex: 0),
            );
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const SettingsPage(),
          );
        }
        if (routeName == AppRoutes.profile) {
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const ProfilePage(),
          );
        }

        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const AppShell(),
        );
    }
  }

  static int _milestoneToViewStep(int milestone) {
    if (milestone <= 1) return 0;
    if (milestone == 2) return 1; // Business
    if (milestone == 3) return 2; // Location
    if (milestone == 4) return 3; // Commerce
    if (milestone == 5) return 4; // Inventory
    if (milestone == 6) return 5; // Team
    return 6; // Ready / Overview
  }

  static String _routeForStep(int step) {
    switch (step) {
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
      default:
        return AppRoutes.overview;
    }
  }
}
