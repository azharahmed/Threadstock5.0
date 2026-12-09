// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/threadstock_typography.dart';

import '../../features/ai_studio/presentation/pages/ai_studio_page.dart';
import '../../features/automations/presentation/pages/automations_page.dart';
import '../../features/insights/presentation/pages/insights_page.dart';
import '../../features/inventory/presentation/pages/inventory_page.dart';
import '../../features/overview/presentation/pages/overview_page.dart';
import '../../features/profile/data/user_profile_service.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/purchasing/presentation/pages/purchasing_page.dart';
import '../../features/sales/data/sales_repository.dart';
import '../../features/sales/presentation/pages/sales_page.dart';
import '../../features/settings/data/business_profile_repository.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/suppliers/presentation/pages/suppliers_page.dart';
import '../../features/transfers/presentation/pages/transfers_page.dart';
import '../../features/catalog/presentation/pages/catalog_manager_page.dart';
import '../../core/responsive/responsive_values.dart';
import '../../core/widgets/safe_image.dart';
import '../../core/widgets/threadstock_tooltip.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/business/app_bootstrap_service.dart';
import '../../core/business/current_business_service.dart';
import '../../core/network/realtime_sync_service.dart';
import '../../core/config/app_preferences_service.dart';
import '../../features/inventory/data/location_repository.dart';
import '../../features/inventory/domain/models/stock_location.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import '../widgets/activity_drawer.dart';
import '../widgets/threadstock_dropdown.dart';
import '../widgets/command_palette_dialog.dart';
import '../widgets/keyboard_shortcuts_dialog.dart';
import '../widgets/switch_business_dialog.dart';
import '../widgets/search_shortcut_coachmark.dart';
import '../../core/auth/auth_service.dart';
import '../../core/auth/authorization_service.dart';
import '../../core/auth/terminal_session_lock_service.dart';
import '../../core/navigation/navigation_guard.dart';
import '../router/app_router.dart';
import 'widgets/terminal_lock_overlay.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'parts/app_shell_selectors.dart';
part 'parts/app_shell_pages.dart';
part 'parts/app_shell_sidebar.dart';
part 'parts/app_shell_topbar.dart';
part 'parts/app_shell_topbar_breadcrumbs_primary.dart';
part 'parts/app_shell_topbar_breadcrumbs_secondary.dart';

class AppNavItemConfig {
  final int index;
  final String label;
  final IconData icon;
  final String? permission;
  final String section;
  final String route;

  const AppNavItemConfig({
    required this.index,
    required this.label,
    required this.icon,
    this.permission,
    required this.section,
    required this.route,
  });
}

class AppShell extends StatefulWidget {
  final int initialIndex;
  final String? currentRoute;
  const AppShell({super.key, this.initialIndex = 0, this.currentRoute});

  /// Authoritative navigation styling tokens to ensure strict visual separation
  /// between Active (selected surface with gold accent and border) and Hover
  /// (subtle translucent neutral tint with no border and no gold accent).
  static const Color navActiveBackgroundColor = Color(0xFFFAF3E8);
  static const Color navActiveBorderColor = Color(0xFFECDCC8);
  static const Color navActiveTextColor = Color(0xFFB37B42);
  static const Color navActiveIconColor = Color(0xFFB37B42);

  static const Color navHoverBackgroundColor = Color(0x59EDE6DA);
  static const Color navFocusBorderColor = Color(0xFFC7B8A1);

  /// Authoritatively maps a route path (including nested sub-routes) to its
  /// owning sidebar navigation index. Uses explicit prefix ownership.
  static int? navIndexForRoute(String? route) {
    if (route == null || route.isEmpty) return null;
    final cleanRoute = route.split('?').first.trim();
    if (cleanRoute == '/' || cleanRoute == AppRoutes.overview) return 0;

    // Check specific catalog sub-routes before broad catalog parent
    if (cleanRoute == '/catalog/collections' ||
        cleanRoute.startsWith('/catalog/collections/')) {
      return 12;
    }
    if (cleanRoute == '/catalog/brands' ||
        cleanRoute.startsWith('/catalog/brands/')) {
      return 13;
    }
    if (cleanRoute == '/catalog/attributes' ||
        cleanRoute.startsWith('/catalog/attributes/')) {
      return 14;
    }
    if (cleanRoute == '/catalog' || cleanRoute.startsWith('/catalog/')) {
      return 11;
    }

    if (cleanRoute == AppRoutes.purchasing ||
        cleanRoute.startsWith('${AppRoutes.purchasing}/')) {
      return 3;
    }
    if (cleanRoute == AppRoutes.transfers ||
        cleanRoute.startsWith('${AppRoutes.transfers}/')) {
      return 4;
    }
    if (cleanRoute == '/suppliers' || cleanRoute.startsWith('/suppliers/')) {
      return 5;
    }
    if (cleanRoute == AppRoutes.inventory ||
        cleanRoute.startsWith('${AppRoutes.inventory}/')) {
      return 1;
    }
    if (cleanRoute == AppRoutes.sales ||
        cleanRoute.startsWith('${AppRoutes.sales}/') ||
        cleanRoute.startsWith('/sale/')) {
      return 2;
    }
    if (cleanRoute == AppRoutes.customers ||
        cleanRoute.startsWith('${AppRoutes.customers}/')) {
      return 15;
    }
    if (cleanRoute == AppRoutes.insights ||
        cleanRoute.startsWith('${AppRoutes.insights}/')) {
      return 6;
    }
    if (cleanRoute == AppRoutes.aiStudio ||
        cleanRoute.startsWith('${AppRoutes.aiStudio}/')) {
      return 7;
    }
    if (cleanRoute == AppRoutes.automations ||
        cleanRoute.startsWith('${AppRoutes.automations}/')) {
      return 8;
    }
    if (cleanRoute == AppRoutes.team ||
        cleanRoute.startsWith('${AppRoutes.team}/')) {
      return 16;
    }
    if (cleanRoute == AppRoutes.settings ||
        cleanRoute.startsWith('${AppRoutes.settings}/')) {
      return 9;
    }
    if (cleanRoute == AppRoutes.profile ||
        cleanRoute.startsWith('${AppRoutes.profile}/')) {
      return 10;
    }

    return null;
  }

  @visibleForTesting
  static Future<void> Function(String newBusinessId)? handleBusinessSwitchHandler;

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  int? _hoveredNavIndex;
  int? _focusedNavIndex;
  String _overviewTitle = 'Overview';
  String _aiStudioTitle = 'Demand Forecast';
  String _aiStudioSubSection = 'demand_forecast';
  String _selectedLocation = 'none';
  String _settingsSection = 'team_directory';
  String _settingsTitle = 'Team & Access';
  String _settingsSubtitle = '';

  bool _showSearchShortcutCoachmark = false;
  String? _resolvedUserName;
  String? _workspaceName;
  String? _workspaceNameBusinessId;
  int? _workspaceNameAuthGeneration;

  String? get _resolvedWorkspaceName =>
      _workspaceNameBusinessId ==
          CurrentBusinessService.instance.currentBusinessId &&
          _workspaceNameAuthGeneration == AuthService.authGeneration
      ? _workspaceName
      : null;
  String? _resolvedUserInitials;
  String? _resolvedUsername; // @username handle from profiles
  late final Listenable _sidebarLogoChanges = Listenable.merge([
    AppPreferencesService.instance.companyLogoChanges,
    CurrentBusinessService.instance,
    AuthorizationService.instance,
    AuthService.instance,
  ]);
  (String, int, int)? _sidebarLogoRead;
  List<StockLocation> _availableLocations = [];
  List<StockLocation> _locationMetadata = [];
  int _locationReadRevision = 0;
  int? _locationActorGeneration;
  bool _locationsLoading = true;
  bool _locationsFailed = false;
  int _accessibleBusinessCount = 0;
  AccessibleBusinessesState _accessibleBusinessesState =
      AccessibleBusinessesState.loading;
  Object? _accessibleBusinessesError;
  bool _searchShortcutChecked = false;
  bool _isSearchFocused = false;
  bool _isAiButtonFocused = false;
  bool _isNotificationsFocused = false;

  /// Notifier that suppresses the location tooltip while the dropdown is open.
  final ValueNotifier<bool> _locationTooltipSuppressed = ValueNotifier<bool>(
    false,
  );
  final TextEditingController _settingsSearchPreviewController =
      TextEditingController(text: 'tax');

  void _updateState(VoidCallback fn) => setState(fn);

  void _safeSetState(VoidCallback fn) {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(fn);
      });
    } else {
      setState(fn);
    }
  }

  static const List<AppNavItemConfig> _navItems = [
    // WORKSPACE
    AppNavItemConfig(
      index: 0,
      label: 'Overview',
      icon: Icons.home_outlined,
      section: 'WORKSPACE',
      route: AppRoutes.overview,
    ),
    AppNavItemConfig(
      index: 1,
      label: 'Inventory',
      icon: Icons.inventory_2_outlined,
      permission: 'inventory.view',
      section: 'WORKSPACE',
      route: AppRoutes.inventory,
    ),
    AppNavItemConfig(
      index: 2,
      label: 'Sales',
      icon: Icons.trending_up_rounded,
      permission: 'sales.view',
      section: 'WORKSPACE',
      route: AppRoutes.sales,
    ),
    AppNavItemConfig(
      index: 15,
      label: 'Customers',
      icon: Icons.group_outlined,
      permission: 'customers.view',
      section: 'WORKSPACE',
      route: AppRoutes.customers,
    ),

    // OPERATIONS
    AppNavItemConfig(
      index: 3,
      label: 'Purchasing',
      icon: Icons.shopping_bag_outlined,
      permission: 'purchasing.view',
      section: 'OPERATIONS',
      route: AppRoutes.purchasing,
    ),
    AppNavItemConfig(
      index: 4,
      label: 'Transfers',
      icon: Icons.sync_alt_rounded,
      permission: 'transfers.view',
      section: 'OPERATIONS',
      route: AppRoutes.transfers,
    ),
    AppNavItemConfig(
      index: 5,
      label: 'Suppliers',
      icon: Icons.people_outline_rounded,
      permission: 'purchasing.manage',
      section: 'OPERATIONS',
      route: '/suppliers',
    ),

    // INTELLIGENCE
    AppNavItemConfig(
      index: 6,
      label: 'Insights',
      icon: Icons.auto_awesome_rounded,
      permission: 'insights.view',
      section: 'INTELLIGENCE',
      route: AppRoutes.insights,
    ),
    AppNavItemConfig(
      index: 7,
      label: 'AI Studio',
      icon: Icons.center_focus_strong_outlined,
      permission: 'insights.view',
      section: 'INTELLIGENCE',
      route: AppRoutes.aiStudio,
    ),
    AppNavItemConfig(
      index: 8,
      label: 'Automations',
      icon: Icons.tune_rounded,
      permission: 'settings.manage',
      section: 'INTELLIGENCE',
      route: AppRoutes.automations,
    ),

    // CATALOG SETUP
    AppNavItemConfig(
      index: 11,
      label: 'Catalog Manager',
      icon: Icons.category_outlined,
      permission: 'inventory.manage',
      section: 'CATALOG SETUP',
      route: '/catalog',
    ),
    AppNavItemConfig(
      index: 12,
      label: 'Collections',
      icon: Icons.collections_bookmark_outlined,
      permission: 'inventory.manage',
      section: 'CATALOG SETUP',
      route: '/catalog/collections',
    ),
    AppNavItemConfig(
      index: 13,
      label: 'Brands',
      icon: Icons.branding_watermark_outlined,
      permission: 'inventory.manage',
      section: 'CATALOG SETUP',
      route: '/catalog/brands',
    ),
    AppNavItemConfig(
      index: 14,
      label: 'Attributes',
      icon: Icons.tune_outlined,
      permission: 'inventory.manage',
      section: 'CATALOG SETUP',
      route: '/catalog/attributes',
    ),
  ];

  @override
  void initState() {
    super.initState();
    final routeIdx = AppShell.navIndexForRoute(widget.currentRoute);
    _selectedIndex = routeIdx ?? widget.initialIndex;
    if (_selectedIndex == 3 && widget.currentRoute != null) {
      final cleanRoute = widget.currentRoute!.split('?').first.trim();
      if (cleanRoute == '${AppRoutes.purchasing}/return-to-supplier' ||
          cleanRoute.contains('return-to-supplier') ||
          cleanRoute.contains('returnToSupplier') ||
          widget.currentRoute!.contains('tab=returns') ||
          widget.currentRoute!.contains('mode=returnToSupplier')) {
        _purchasingSubSection = 'returnToSupplier';
        _purchasingTitle = 'Return to Supplier';
      }
    }
    if (_selectedIndex == 1 && widget.currentRoute != null) {
      final cleanRoute = widget.currentRoute!.split('?').first.trim();
      if (cleanRoute == AppRoutes.damagedStock ||
          cleanRoute.contains('damaged-stock')) {
        _inventoryTitle = 'Damaged Stock & Quarantine';
      } else if (cleanRoute == AppRoutes.ageing ||
          cleanRoute.contains('ageing')) {
        _inventoryTitle = 'Stock Ageing Report';
      }
    }
    _checkSearchShortcutTutorial();
    _loadRealBusinessAndLocations();
    CurrentBusinessService.instance.addListener(_onBusinessChanged);
    RealtimeSyncService.instance.bindToAppLifecycle();
    HeldSalesCount.instance.addListener(_onHeldSalesCount);
    AuthorizationService.instance.addListener(_onAuthChanged);
    AuthService.instance.addListener(_onLocationActorChanged);
    UserProfileService.instance.addListener(_onProfileChanged);
    TerminalSessionLockService.instance.addListener(_onTerminalLockChanged);
    TerminalSessionLockService.instance.attachShell();
    _refreshSidebarLogo();
    _refreshHeldSalesCount();
    AppShell.handleBusinessSwitchHandler = _handleBusinessSwitch;
  }

  void _onTerminalLockChanged() {
    _safeSetState(() {});
  }

  void _onProfileChanged() {
    if (!mounted) return;
    final profile = UserProfileService.instance.currentProfile;
    if (profile != null) {
      _safeSetState(() {
        _resolvedUserName = profile.displayName;
        _resolvedUserInitials = profile.initials;
        if (profile.username != null && profile.username!.isNotEmpty) {
          _resolvedUsername = profile.username;
        }
      });
    }
  }

  void _onAuthChanged() {
    if (!mounted) return;
    _refreshSidebarLogo();
    _safeSetState(_syncOperationalLocation);
  }

  void _onLocationActorChanged() {
    if (_locationActorGeneration == AuthService.authGeneration) return;
    _refreshSidebarLogo();
    _loadOperationalLocations(
      CurrentBusinessService.instance.currentBusinessId,
    );
  }

  String? _lastLoadedBusinessId;

  void _onBusinessChanged() {
    if (AuthService.instance.currentSession == null || !mounted) return;
    _refreshSidebarLogo();
    final curBizId = CurrentBusinessService.instance.currentBusinessId;
    if (curBizId != null &&
        curBizId.isNotEmpty &&
        curBizId == _lastLoadedBusinessId) {
      // Business identity did not change. This notification was a location scope update.
      // Sync shell's selected location without reloading business metadata, members, or held sales.
      final newLoc =
          CurrentBusinessService.instance.currentLocationId ?? 'none';
      if (_selectedLocation != newLoc) {
        _safeSetState(_syncOperationalLocation);
      }
      return;
    }
    _loadRealBusinessAndLocations();
  }

  bool _canReadSidebarLogo(String? businessId) {
    final actorId = AuthService.instance.currentSession?.user.id;
    final authorization = AuthorizationService.instance;
    return businessId != null &&
        actorId != null &&
        authorization.lastRefreshedUserId == actorId &&
        authorization.lastRefreshedBusinessId == businessId &&
        authorization.hasVerifiedLocationScope(businessId) &&
        (authorization.isOwner || authorization.membershipStatus == 'active');
  }

  void _refreshSidebarLogo() {
    final business = CurrentBusinessService.instance;
    final businessId = business.currentBusinessId;
    if (businessId == null || !_canReadSidebarLogo(businessId)) {
      _sidebarLogoRead = null;
      return;
    }
    final authorization = AuthorizationService.instance;
    final read = (
      businessId,
      AuthService.authGeneration,
      authorization.refreshGeneration,
    );
    if (_sidebarLogoRead == read) return;
    _sidebarLogoRead = read;
    unawaited(
      BusinessProfileRepository().refreshCompanyLogo(
        businessId: businessId,
        isCurrent: () =>
            mounted &&
            _sidebarLogoRead == read &&
            AuthService.authGeneration == read.$2 &&
            authorization.refreshGeneration == read.$3 &&
            business.currentBusinessId == businessId &&
            _canReadSidebarLogo(businessId),
      ),
    );
  }

  @visibleForTesting
  Future<void> handleBusinessSwitch(String newBusinessId) =>
      _handleBusinessSwitch(newBusinessId);

  /// Handles an explicit business switch from [SwitchBusinessDialog].
  ///
  /// Authoritative switch sequence:
  /// 1. Authoritative access validation: verifies the account has genuine access to [newBusinessId].
  /// 2. Account change guard: aborts if user or authGeneration changes during outstanding load.
  /// 3. Clear stale onboarding cache for the prior business.
  /// 4. Load authoritative onboarding progress from Supabase.
  /// 5. Update active business context and refresh authorization permissions.
  /// 6. Error handling: if validation or load fails, context remains safely bound to the previous
  ///    tenant with permissions refreshed, and an error is presented without tenant leakage.
  /// 7. Route based on onboarding status: stays in AppShell if completed, or redirects to
  ///    the first incomplete step if still mid-onboarding.
  Future<void> _handleBusinessSwitch(String newBusinessId) async {
    final previousBusinessId = CurrentBusinessService.instance.currentBusinessId;
    final startAuthGeneration = AuthService.authGeneration;
    final startUserId = AuthService.instance.currentUser?.id;

    bool isStale() {
      if (!mounted) return true;
      if (AuthService.authGeneration != startAuthGeneration) return true;
      if (AuthService.instance.currentUser?.id != startUserId) return true;
      return false;
    }

    try {
      // 1. Authoritative access validation: verify user actually has access to newBusinessId
      final accessible = await CurrentBusinessService.instance.getAccessibleBusinesses();

      // Guard against account changes during discovery load
      if (isStale()) {
        AppLogger.debug('AppShell', 'Aborting business switch: account or auth changed during discovery.');
        return;
      }

      final isAuthorized = accessible.any((b) => b.id == newBusinessId);
      if (!isAuthorized) {
        throw StateError('Unauthorized: Account does not have access to business $newBusinessId');
      }

      // 2. Clear stale onboarding cache before loading new business.
      if (previousBusinessId != null && previousBusinessId.isNotEmpty) {
        OnboardingRepository.instance.clearCacheForBusiness(previousBusinessId);
      }

      // 3. Load authoritative onboarding state for the new business from Supabase.
      final progress = await OnboardingRepository.instance
          .loadProgressForBusiness(newBusinessId);

      // Guard against account changes during onboarding load
      if (isStale()) {
        AppLogger.debug('AppShell', 'Aborting business switch: account or auth changed during onboarding load.');
        return;
      }

      // 4. Update current business context and refresh permissions
      CurrentBusinessService.instance.setCurrentBusinessId(newBusinessId);
      await AuthorizationService.instance.refreshAuthorization(businessId: newBusinessId);

      // Guard against account changes during permission refresh
      if (isStale()) {
        AppLogger.debug('AppShell', 'Aborting business switch: account or auth changed during permission refresh.');
        return;
      }

      // 5. Route based on the new business's onboarding status.
      if (progress.isOnboardingCompleted) {
        // Business is fully onboarded — stay in (or navigate to) the app shell.
        // Reload locations/workspace name for the new business.
        unawaited(_loadRealBusinessAndLocations());
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.apartment_rounded,
                  color: Color(0xFFD5A46C),
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Switched workspace successfully.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF1E1B18),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            margin: const EdgeInsets.all(20),
            duration: const Duration(milliseconds: 3000),
          ),
        );
      } else {
        // Business is still mid-onboarding — redirect to the correct step without altering milestones.
        final firstIncomplete = progress.firstIncompleteStep;
        final targetRoute = AppBootstrapService.routeForStep(firstIncomplete);
        if (!mounted) return;
        unawaited(NavigationGuard.safePushNamedAndRemoveUntil(
          context,
          targetRoute,
          (route) => false,
          source: 'AppShell._handleBusinessSwitch.midOnboarding',
        ));
      }
    } catch (e) {
      AppLogger.warn('AppShell', 'Failed business switch to $newBusinessId: $e');

      // CRITICAL: A stale operation must never restore an old account’s business,
      // refresh permissions for that old context, or announce error across account boundaries.
      if (isStale()) {
        AppLogger.warn('AppShell', 'Stale account in error recovery: skipping rollback and UI.');
        return;
      }

      // Same-account error recovery: restore context and permissions appropriately
      if (previousBusinessId != null &&
          CurrentBusinessService.instance.currentBusinessId != previousBusinessId) {
        CurrentBusinessService.instance.setCurrentBusinessId(previousBusinessId);
      }
      try {
        await AuthorizationService.instance.refreshAuthorization(
          businessId: previousBusinessId,
        );
      } catch (err) {
        AppLogger.warn('AppShell', 'Warning refreshing authorization during error recovery: $err');
      }

      // Guard again after async permission refresh in error recovery
      if (isStale()) {
        AppLogger.warn('AppShell', 'Stale account after error recovery refresh: skipping UI.');
        return;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: Color(0xFFE57373),
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Failed to switch workspace: $e',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF321A18),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          margin: const EdgeInsets.all(20),
          duration: const Duration(milliseconds: 4000),
        ),
      );
    }
  }

  void _onHeldSalesCount() {
    _safeSetState(() {});
  }

  Timer? _heldSalesRefreshDebounce;

  void _refreshHeldSalesCount() {
    _heldSalesRefreshDebounce?.cancel();
    _heldSalesRefreshDebounce = Timer(
      const Duration(milliseconds: 300),
      () async {
        try {
          await SalesRepository.instance.countHeldSales();
        } catch (error, stackTrace) {
          AppLogger.swallowed('AppShell', 'Handled exception in Duration', error, stackTrace);
        }
      },
    );
  }

  @override
  void dispose() {
    _heldSalesRefreshDebounce?.cancel();
    if (AppShell.handleBusinessSwitchHandler == _handleBusinessSwitch) {
      AppShell.handleBusinessSwitchHandler = null;
    }
    CurrentBusinessService.instance.removeListener(_onBusinessChanged);
    HeldSalesCount.instance.removeListener(_onHeldSalesCount);
    AuthorizationService.instance.removeListener(_onAuthChanged);
    AuthService.instance.removeListener(_onLocationActorChanged);
    UserProfileService.instance.removeListener(_onProfileChanged);
    TerminalSessionLockService.instance.removeListener(_onTerminalLockChanged);
    TerminalSessionLockService.instance.detachShell();
    _locationTooltipSuppressed.dispose();
    _settingsSearchPreviewController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newRouteIdx = AppShell.navIndexForRoute(widget.currentRoute);
    final targetIndex = newRouteIdx ?? widget.initialIndex;
    final oldRouteIdx = AppShell.navIndexForRoute(oldWidget.currentRoute);
    final oldTargetIndex = oldRouteIdx ?? oldWidget.initialIndex;
    if (targetIndex != oldTargetIndex && targetIndex != _selectedIndex) {
      FocusManager.instance.primaryFocus?.unfocus();
      _safeSetState(() {
        _selectedIndex = targetIndex;
        _hoveredNavIndex = null;
        _focusedNavIndex = null;
      });
    }
    if (_selectedIndex == 3 && widget.currentRoute != null) {
      final cleanRoute = widget.currentRoute!.split('?').first.trim();
      if (cleanRoute == '${AppRoutes.purchasing}/return-to-supplier' ||
          cleanRoute.contains('return-to-supplier') ||
          cleanRoute.contains('returnToSupplier') ||
          widget.currentRoute!.contains('tab=returns') ||
          widget.currentRoute!.contains('mode=returnToSupplier')) {
        if (_purchasingSubSection != 'returnToSupplier') {
          _safeSetState(() {
            _purchasingSubSection = 'returnToSupplier';
            _purchasingTitle = 'Return to Supplier';
          });
        }
      }
    }
    if (_selectedIndex == 1 && widget.currentRoute != null) {
      final cleanRoute = widget.currentRoute!.split('?').first.trim();
      if (cleanRoute == AppRoutes.damagedStock ||
          cleanRoute.contains('damaged-stock')) {
        if (_inventoryTitle != 'Damaged Stock & Quarantine') {
          _safeSetState(() {
            _inventoryTitle = 'Damaged Stock & Quarantine';
          });
        }
      } else if (cleanRoute == AppRoutes.ageing ||
          cleanRoute.contains('ageing')) {
        if (_inventoryTitle != 'Stock Ageing Report') {
          _safeSetState(() {
            _inventoryTitle = 'Stock Ageing Report';
          });
        }
      }
    }
    if (_selectedIndex == 6 && widget.currentRoute != null) {
      final cleanRoute = widget.currentRoute!.split('?').first.trim();
      if (cleanRoute.contains('weekly-sales-summary')) {
        if (_insightsSubSection != 'weekly_sales_summary') {
          _safeSetState(() {
            _insightsSubSection = 'weekly_sales_summary';
            _insightsTitle = 'Weekly Sales Summary';
          });
        }
      } else if (cleanRoute.contains('restock-recommendation')) {
        if (_insightsSubSection != 'restock_recommendation') {
          _safeSetState(() {
            _insightsSubSection = 'restock_recommendation';
            _insightsTitle = 'Restock Recommendation';
          });
        }
      } else if (cleanRoute.contains('report-studio') || cleanRoute.contains('reports')) {
        if (_insightsSubSection != 'report_studio') {
          _safeSetState(() {
            _insightsSubSection = 'report_studio';
            _insightsTitle = 'Report Studio';
          });
        }
      }
    }
  }

  /// Last Navigator route name that was synchronized into [_selectedIndex].
  /// ModalRoute.of() re-fires didChangeDependencies whenever route status
  /// changes (e.g. a dialog/sheet opens or closes above this route). Syncing
  /// only on an actual route-name change prevents those events from resetting
  /// an in-shell selection made after the route was entered.
  String? _syncedRouteName;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.currentRoute != null) return;
    final routeName = ModalRoute.of(context)?.settings.name;
    if (routeName == _syncedRouteName) return;
    _syncedRouteName = routeName;
    if (routeName == null || routeName == '/') return;
    final routeIndex = AppShell.navIndexForRoute(routeName);
    if (routeIndex != null && routeIndex != _selectedIndex) {
      FocusManager.instance.primaryFocus?.unfocus();
      _selectedIndex = routeIndex;
      _hoveredNavIndex = null;
      _focusedNavIndex = null;
    }
    if (_selectedIndex == 3) {
      final cleanRoute = routeName.split('?').first.trim();
      if (cleanRoute == '${AppRoutes.purchasing}/return-to-supplier' ||
          cleanRoute.contains('return-to-supplier') ||
          cleanRoute.contains('returnToSupplier') ||
          routeName.contains('tab=returns') ||
          routeName.contains('mode=returnToSupplier')) {
        if (_purchasingSubSection != 'returnToSupplier') {
          _safeSetState(() {
            _purchasingSubSection = 'returnToSupplier';
            _purchasingTitle = 'Return to Supplier';
          });
        }
      }
    }
    if (_selectedIndex == 1) {
      final cleanRoute = routeName.split('?').first.trim();
      if (cleanRoute == AppRoutes.damagedStock ||
          cleanRoute.contains('damaged-stock')) {
        if (_inventoryTitle != 'Damaged Stock & Quarantine') {
          _safeSetState(() {
            _inventoryTitle = 'Damaged Stock & Quarantine';
          });
        }
      } else if (cleanRoute == AppRoutes.ageing ||
          cleanRoute.contains('ageing')) {
        if (_inventoryTitle != 'Stock Ageing Report') {
          _safeSetState(() {
            _inventoryTitle = 'Stock Ageing Report';
          });
        }
      }
    }
    if (_selectedIndex == 6) {
      final cleanRoute = routeName.split('?').first.trim();
      if (cleanRoute.contains('weekly-sales-summary')) {
        if (_insightsSubSection != 'weekly_sales_summary') {
          _safeSetState(() {
            _insightsSubSection = 'weekly_sales_summary';
            _insightsTitle = 'Weekly Sales Summary';
          });
        }
      } else if (cleanRoute.contains('restock-recommendation')) {
        if (_insightsSubSection != 'restock_recommendation') {
          _safeSetState(() {
            _insightsSubSection = 'restock_recommendation';
            _insightsTitle = 'Restock Recommendation';
          });
        }
      } else if (cleanRoute.contains('report-studio') || cleanRoute.contains('reports')) {
        if (_insightsSubSection != 'report_studio') {
          _safeSetState(() {
            _insightsSubSection = 'report_studio';
            _insightsTitle = 'Report Studio';
          });
        }
      }
    }
  }

  void _checkSearchShortcutTutorial() {
    if (_searchShortcutChecked) return;
    _searchShortcutChecked = true;
    if (!AppPreferencesService.instance.isDashboardSearchShortcutHintSeenSync) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_showSearchShortcutCoachmark) {
          _safeSetState(() {
            _showSearchShortcutCoachmark = true;
          });
        }
      });
    }
  }

  Future<void> _loadRealBusinessAndLocations() async {
    final generation = AuthService.authGeneration;
    final bool hasSession =
        AuthService.instance.currentSession != null ||
        AppRouter.authOverrideForTesting == true;
    if (!hasSession || !mounted) return;

    final bizId =
        CurrentBusinessService.instance.currentBusinessId ??
        await CurrentBusinessService.instance.resolveCurrentBusinessId();
    if (generation != AuthService.authGeneration || !hasSession || !mounted) {
      return;
    }
    _lastLoadedBusinessId = bizId;
    unawaited(_loadOperationalLocations(bizId));
    final biz = CurrentBusinessService.instance.currentBusiness;
    final onboardingProgress = OnboardingRepository.instance.currentProgress;

    String? customDisplayName;
    if (bizId != null && bizId.isNotEmpty) {
      try {
        final profileRow = await Supabase.instance.client
            .from('business_profile_settings')
            .select('display_name')
            .eq('business_id', bizId)
            .maybeSingle();
        final dn = profileRow?['display_name'] as String?;
        if (dn != null && dn.trim().isNotEmpty) {
          customDisplayName = dn.trim();
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('AppShell', 'Handled exception in _loadRealBusinessAndLocations', error, stackTrace);
      }
    }

    String wsName =
        customDisplayName ??
        (biz?.id == bizId ? biz?.legalName : null) ??
        (onboardingProgress.businessId == bizId
            ? onboardingProgress.businessName
            : null) ??
        'ThreadStock Workspace';

    String? uName;
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        final meta = user.userMetadata?['full_name'] as String?;
        final metaUsername = user.userMetadata?['username'] as String?;
        if (meta != null && meta.trim().isNotEmpty) {
          uName = meta.trim();
        }
        // Always try profile for the most up-to-date values
        try {
          final profile = await UserProfileService.instance.loadProfile();
          if (profile != null) {
            uName = profile.displayName;
            if (profile.username != null && profile.username!.isNotEmpty) {
              _resolvedUsername = profile.username;
            }
          } else {
            uName ??= meta?.trim();
          }
        } catch (_) {
          if (uName == null && meta != null) uName = meta.trim();
          if (_resolvedUsername == null && metaUsername != null) {
            _resolvedUsername = metaUsername;
          }
        }
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('AppShell', 'Handled exception in _loadRealBusinessAndLocations', error, stackTrace);
    }

    String displayName = uName ?? 'Owner';
    String initials = 'TS';
    if (uName != null && uName.trim().isNotEmpty) {
      final parts = uName.trim().split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
        initials = '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
        initials = parts[0]
            .substring(0, parts[0].length >= 2 ? 2 : 1)
            .toUpperCase();
      }
    }

    AccessibleBusinessesState bizState = AccessibleBusinessesState.loading;
    int? bizCount;
    Object? bizError;
    try {
      final accessibleList = await CurrentBusinessService.instance
          .getAccessibleBusinesses();
      bizCount = accessibleList.length;
      bizState = AccessibleBusinessesState.success;
    } catch (e) {
      bizError = e;
      bizState = AccessibleBusinessesState.failure;
      bizCount = null;
    }

    if (mounted &&
        generation == AuthService.authGeneration &&
        bizId == CurrentBusinessService.instance.currentBusinessId) {
      setState(() {
        _workspaceName = wsName;
        _workspaceNameBusinessId = bizId;
        _workspaceNameAuthGeneration = generation;
        _resolvedUserName = displayName;
        _resolvedUserInitials = initials;
        _accessibleBusinessCount = bizCount ?? 0;
        _accessibleBusinessesState = bizState;
        _accessibleBusinessesError = bizError;
      });
      _refreshHeldSalesCount();
    }
  }

  Future<void> _loadOperationalLocations(String? businessId) async {
    final revision = ++_locationReadRevision;
    final actor = AuthService.authGeneration;
    _locationActorGeneration = actor;
    _safeSetState(() {
      _locationsLoading = businessId != null;
      _locationsFailed = false;
      _locationMetadata = [];
      _syncOperationalLocation();
    });
    if (businessId == null) return;

    List<StockLocation>? locations;
    try {
      locations = await LocationRepository().getLocations(
        businessId: businessId,
        requireFresh: AppRouter.authOverrideForTesting != true,
      );
    } catch (error, stackTrace) {
      // The header reports a failed read separately from a verified empty scope.
      AppLogger.swallowed('AppShell', 'Handled exception in LocationRepository', error, stackTrace);
    }
    _safeSetState(() {
      if (revision != _locationReadRevision ||
          actor != AuthService.authGeneration ||
          businessId != CurrentBusinessService.instance.currentBusinessId) {
        return;
      }
      _locationsLoading = false;
      _locationsFailed = locations == null;
      _locationMetadata = locations ?? [];
      _syncOperationalLocation();
    });
  }

  void _syncOperationalLocation() {
    final business = CurrentBusinessService.instance;
    final businessId = business.currentBusinessId;
    _availableLocations =
        businessId != null &&
            _locationActorGeneration == AuthService.authGeneration
        ? business.authorizedLocations(businessId, _locationMetadata)
        : [];
    final selected = businessId == null
        ? null
        : business.resolveOperationalLocation(businessId, _availableLocations);
    _selectedLocation = selected ?? 'none';
    if (selected == null) {
      business.clearOperationalLocation();
    } else if (selected != business.currentLocationId ||
        business.currentInventoryLocationId == 'none') {
      business.setSelectedLocation(selected);
    }
  }

  String get _currentLocationDisplay {
    if (_selectedLocation == 'all') {
      return 'All Locations';
    }
    if (_availableLocations.isNotEmpty) {
      return _availableLocations
          .firstWhere(
            (l) => l.id == _selectedLocation,
            orElse: () => _availableLocations.first,
          )
          .name;
    }
    return _locationStateLabel;
  }

  String get _locationStateLabel {
    final authorization = AuthorizationService.instance;
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (_locationsLoading || authorization.isLoading)
      return 'Loading locations…';
    if (_locationsFailed ||
        businessId == null ||
        !authorization.hasVerifiedLocationScope(businessId)) {
      return 'Location access unavailable';
    }
    return _locationMetadata.isEmpty && authorization.isOwner
        ? 'No location configured'
        : 'No accessible locations';
  }

  bool _isActivityDrawerOpen = false;
  String _inventoryTitle = 'Inventory';
  String _catalogSubSection = 'categories';
  String _salesTitle = 'Sales';
  String _salesSubSection = 'overview';
  String _purchasingTitle = 'Purchasing';
  String _purchasingSubSection = 'purchaseOrders';
  String? _purchasingInitialSupplierId;
  String? _purchasingInitialSupplierName;
  String? _purchasingInitialProductId;
  String? _purchasingInitialProductName;
  String? _purchasingInitialVariantId;
  String? _purchasingInitialVariantName;
  String? _purchasingInitialSku;
  String? _purchasingInitialLocationId;
  int? _purchasingInitialCostPrice;
  int? _purchasingInitialAvailable;
  String _transfersTitle = 'Stock Transfers';
  String _suppliersTitle = 'Partner Directory';
  String _insightsTitle = 'Report Studio';
  String _insightsSubSection = 'report_studio';
  String _automationsTitle = 'Create Automation';

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        // Modifier-only keys (Alt, Control, Shift, Meta) alone must be no-ops
        if (event.logicalKey == LogicalKeyboardKey.alt ||
            event.logicalKey == LogicalKeyboardKey.altLeft ||
            event.logicalKey == LogicalKeyboardKey.altRight ||
            event.logicalKey == LogicalKeyboardKey.control ||
            event.logicalKey == LogicalKeyboardKey.controlLeft ||
            event.logicalKey == LogicalKeyboardKey.controlRight ||
            event.logicalKey == LogicalKeyboardKey.shift ||
            event.logicalKey == LogicalKeyboardKey.shiftLeft ||
            event.logicalKey == LogicalKeyboardKey.shiftRight ||
            event.logicalKey == LogicalKeyboardKey.meta ||
            event.logicalKey == LogicalKeyboardKey.metaLeft ||
            event.logicalKey == LogicalKeyboardKey.metaRight) {
          return KeyEventResult.ignored;
        }

        if (event is KeyDownEvent) {
          TerminalSessionLockService.instance.recordActivity();
          if (TerminalSessionLockService.instance.isLocked) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.escape &&
              _showSearchShortcutCoachmark) {
            AppPreferencesService.instance
                .markDashboardSearchShortcutHintSeen();
            setState(() => _showSearchShortcutCoachmark = false);
            return KeyEventResult.handled;
          }
          if ((event.logicalKey == LogicalKeyboardKey.keyK) &&
              (HardwareKeyboard.instance.isMetaPressed ||
                  HardwareKeyboard.instance.isControlPressed)) {
            _openCommandPalette();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.slash &&
              (HardwareKeyboard.instance.isMetaPressed ||
                  HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isShiftPressed)) {
            KeyboardShortcutsDialog.show(context);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            TerminalSessionLockService.instance.recordActivity(),
        onPointerSignal: (_) =>
            TerminalSessionLockService.instance.recordActivity(),
        child: Stack(
          children: [
            Scaffold(
              body: Row(
          children: [
            // Left ThreadStock Desktop Sidebar (isolated raster layer)
            RepaintBoundary(child: _buildSidebar()),

            // Main Workspace Area with Background Texture
            Expanded(
              child: Container(
                color: const Color(0xFFF6F1EA),
                child: Stack(
                  children: [
                    // Atmospheric Silk & Sunlight Background (30% Opacity)
                    // Uses Image.opacity instead of Opacity widget to avoid
                    // full-screen GPU saveLayer allocations on every repaint.
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: Image.asset(
                          'Assets/Desktop_Background.png',
                          fit: BoxFit.cover,
                          opacity: const AlwaysStoppedAnimation<double>(0.30),
                          filterQuality: FilterQuality.low,
                        ),
                      ),
                    ),

                    // Foreground Content: Top Bar + Active Page
                    Column(
                      children: [
                        // Top Navigation Bar
                        RepaintBoundary(child: _buildTopBar()),

                        // Active View with Activity Drawer overlay
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: RepaintBoundary(
                                  child: _buildActivePage(),
                                ),
                              ),

                              // Quick Search Shortcut Coachmark (auto-dismissing, non-blocking)
                              if (_showSearchShortcutCoachmark &&
                                  _selectedIndex == 0)
                                Positioned(
                                  top: 14,
                                  right: 28,
                                  child: SearchShortcutCoachmark(
                                    onDismiss: () {
                                      AppPreferencesService.instance
                                          .markDashboardSearchShortcutHintSeen();
                                      if (mounted) {
                                        setState(
                                          () => _showSearchShortcutCoachmark =
                                              false,
                                        );
                                      }
                                    },
                                  ),
                                ),

                              // Scrim over page content
                              if (_isActivityDrawerOpen)
                                Positioned.fill(
                                  child: GestureDetector(
                                    onTap: () => setState(
                                      () => _isActivityDrawerOpen = false,
                                    ),
                                    child: Container(
                                      color: Colors.black.withOpacity(0.18),
                                    ),
                                  ),
                                ),

                              // Activity Drawer anchored to the right
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                                top: 0,
                                bottom: 0,
                                right: _isActivityDrawerOpen ? 0 : -460,
                                width: 440,
                                child: ActivityDrawer(
                                  onClose: () => setState(
                                    () => _isActivityDrawerOpen = false,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
            if (TerminalSessionLockService.instance.isLocked)
              const Positioned.fill(
                child: TerminalLockOverlay(),
              ),
          ],
        ),
      ),
    );
  }

}
