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
import '../../core/navigation/navigation_guard.dart';
import '../router/app_router.dart';
import 'package:threadstock/core/logging/app_logger.dart';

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
    _refreshSidebarLogo();
    _refreshHeldSalesCount();
    AppShell.handleBusinessSwitchHandler = _handleBusinessSwitch;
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
        debugPrint('[AppShell] Aborting business switch: account or auth changed during discovery.');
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
        debugPrint('[AppShell] Aborting business switch: account or auth changed during onboarding load.');
        return;
      }

      // 4. Update current business context and refresh permissions
      CurrentBusinessService.instance.setCurrentBusinessId(newBusinessId);
      await AuthorizationService.instance.refreshAuthorization(businessId: newBusinessId);

      // Guard against account changes during permission refresh
      if (isStale()) {
        debugPrint('[AppShell] Aborting business switch: account or auth changed during permission refresh.');
        return;
      }

      // 5. Route based on the new business's onboarding status.
      if (progress.isOnboardingCompleted) {
        // Business is fully onboarded — stay in (or navigate to) the app shell.
        // Reload locations/workspace name for the new business.
        _loadRealBusinessAndLocations();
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
        NavigationGuard.safePushNamedAndRemoveUntil(
          context,
          targetRoute,
          (route) => false,
          source: 'AppShell._handleBusinessSwitch.midOnboarding',
        );
      }
    } catch (e) {
      debugPrint('[AppShell] Failed business switch to $newBusinessId: $e');

      // CRITICAL: A stale operation must never restore an old account’s business,
      // refresh permissions for that old context, or announce error across account boundaries.
      if (isStale()) {
        debugPrint('[AppShell] Stale account in error recovery: skipping rollback and UI.');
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
        debugPrint(
          '[AppShell] Warning refreshing authorization during error recovery: $err',
        );
      }

      // Guard again after async permission refresh in error recovery
      if (isStale()) {
        debugPrint('[AppShell] Stale account after error recovery refresh: skipping UI.');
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
    _locationTooltipSuppressed.dispose();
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
    _loadOperationalLocations(bizId);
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

  Widget _buildInsightsViewSelector() {
    return PopupMenuButton<String>(
      key: const ValueKey('topbar_insights_view_dropdown'),
      tooltip: 'Switch Insights View',
      offset: const Offset(0, 36),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      onSelected: (val) {
        setState(() {
          _insightsSubSection = val;
          if (val == 'report_studio') {
            _insightsTitle = 'Report Studio';
          } else if (val == 'weekly_sales_summary') {
            _insightsTitle = 'Weekly Sales Summary';
          } else if (val == 'restock_recommendation') {
            _insightsTitle = 'Restock Recommendation';
          } else if (val == 'dead_stock') {
            _insightsTitle = 'Dead Stock Analysis';
          } else if (val == 'anomaly_center') {
            _insightsTitle = 'Anomaly Center';
          } else if (val == 'forecast_accuracy') {
            _insightsTitle = 'Forecast Accuracy';
          } else if (val == 'profitability') {
            _insightsTitle = 'Profitability Analysis';
          } else if (val == 'locations') {
            _insightsTitle = 'Location Comparison';
          } else if (val == 'suppliers') {
            _insightsTitle = 'Supplier Performance';
          }
        });
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          key: const ValueKey('insights_menu_report_studio'),
          value: 'report_studio',
          child: Row(
            children: [
              const Icon(Icons.bar_chart_rounded, size: 16, color: Color(0xFF8D6433)),
              const SizedBox(width: 8),
              Text(
                'Report Studio',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'report_studio' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_weekly_sales'),
          value: 'weekly_sales_summary',
          child: Row(
            children: [
              const Icon(Icons.table_chart_outlined, size: 16, color: Color(0xFF2662A6)),
              const SizedBox(width: 8),
              Text(
                'Weekly Sales Summary',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'weekly_sales_summary' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_restock'),
          value: 'restock_recommendation',
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, size: 16, color: Color(0xFF2E6E38)),
              const SizedBox(width: 8),
              Text(
                'Restock Recommendation',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'restock_recommendation' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_dead_stock'),
          value: 'dead_stock',
          child: Row(
            children: [
              const Icon(Icons.archive_outlined, size: 16, color: Color(0xFF6B6358)),
              const SizedBox(width: 8),
              Text(
                'Dead Stock Analysis',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'dead_stock' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_anomalies'),
          value: 'anomaly_center',
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB45309)),
              const SizedBox(width: 8),
              Text(
                'Anomaly Center',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'anomaly_center' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF1EBE4),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFDED5CA)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Views',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationDropdown() {
    final business = CurrentBusinessService.instance;
    final businessId = business.currentBusinessId;
    final canSelectAll =
        businessId != null && business.canSelectAllLocations(businessId);
    if (_availableLocations.isEmpty) {
      return Row(
        key: const ValueKey('topbar_location_empty_state'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF3ECE2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.location_off_outlined,
                  size: 14,
                  color: Color(0xFF8C8478),
                ),
                const SizedBox(width: 6),
                Text(
                  _locationStateLabel,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ],
            ),
          ),
          if (_locationStateLabel == 'No location configured' &&
              AuthorizationService.instance.can('settings.manage')) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: () {
                setState(() {
                  _selectedIndex = 9;
                  _settingsSection = 'add_location';
                  _settingsTitle = 'Add Location';
                });
              },
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFFD4AF37).withOpacity(0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 14,
                      color: Color(0xFF997A15),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Add Location',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF997A15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }

    return ThreadStockTooltip.fromKey(
      TooltipKey.locationSelector,
      suppressNotifier: _locationTooltipSuppressed,
      child: ThreadStockDropdown<String>(
        key: const ValueKey('topbar_location_dropdown'),
        value: _selectedLocation,
        isBorderless: true,
        menuWidth: 260,
        triggerLabel: (item) => item.title,
        onMenuStateChanged: (isOpen) {
          _locationTooltipSuppressed.value = isOpen;
        },
        items: [
          if (canSelectAll)
            const ThreadStockDropdownItem(
              value: 'all',
              title: 'All Locations',
              icon: Icons.storefront_outlined,
            ),
          ..._availableLocations.map(
            (l) => ThreadStockDropdownItem(
              value: l.id,
              title: (l.city != null && l.city!.trim().isNotEmpty)
                  ? '${l.name} (${l.city!.trim()})'
                  : l.name,
              subtitle: l.locationType == 'warehouse'
                  ? 'Warehouse'
                  : 'Retail Store',
              icon: Icons.warehouse_outlined,
            ),
          ),
        ],
        onChanged: (val) {
          if (businessId != business.currentBusinessId || businessId == null)
            return;
          if ((val == 'all' && business.canSelectAllLocations(businessId)) ||
              _availableLocations.any(
                (location) =>
                    location.id == val &&
                    AuthorizationService.instance.hasLocationAccess(
                      val,
                      businessId: businessId,
                    ),
              )) {
            setState(() => _selectedLocation = val);
            CurrentBusinessService.instance.setSelectedLocation(val);
          }
        },
        footerAction: ThreadStockDropdownAction(
          label: 'Manage locations',
          icon: Icons.settings_outlined,
          onTap: () {
            setState(() => _selectedIndex = 9);
          },
        ),
      ),
    );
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

  String _getSearchHint() {
    if (_selectedIndex == 9) {
      if (_settingsSection == 'add_location') {
        return 'Search settings...';
      }
      if (_settingsSection == 'locations') {
        return 'Search settings, locations or help...';
      }
      if (_settingsSection == 'taxes_currency') {
        return 'Search settings or configuration...';
      }
      if (_settingsSection == 'documents_templates') {
        return 'Search settings, documents or help...';
      }
      if (_settingsSection == 'team_directory') {
        return 'Search ThreadStock or ask AI...';
      }
      if (_settingsSection == 'roles_permissions') {
        return 'Search roles, people or permissions...';
      }
      if (_settingsSection == 'security_sso' ||
          _settingsSection == 'security' ||
          _settingsTitle.contains('Security')) {
        return 'Search settings, users or help...';
      }
      if (_settingsSection == 'sales_channels' ||
          _settingsTitle.contains('Sales Channels')) {
        return 'Search settings or ask AI...';
      }
      if (_settingsSection == 'notification_settings' ||
          _settingsSection == 'notifications_schema' ||
          _settingsTitle.contains('Notification') ||
          _settingsSection == 'barcode_printing' ||
          _settingsSection == 'barcode' ||
          _settingsTitle.contains('Barcode') ||
          _settingsSection == 'inventory_rules' ||
          _settingsSection == 'rules' ||
          _settingsTitle.contains('Inventory Rules') ||
          _settingsSection == 'purchasing_defaults' ||
          _settingsSection == 'purchasing' ||
          _settingsTitle.contains('Purchasing Defaults') ||
          _settingsSection == 'transfer_settings' ||
          _settingsSection == 'transfer_defaults' ||
          _settingsTitle.contains('Transfer Settings') ||
          _settingsSection == 'import_export' ||
          _settingsSection == 'import_export_studio' ||
          _settingsSection == 'import_export_center' ||
          _settingsTitle.contains('Import / Export') ||
          _settingsSection == 'api_webhooks' ||
          _settingsSection == 'webhooks' ||
          _settingsTitle.contains('API & Webhooks') ||
          _settingsSection == 'audit_log' ||
          _settingsSection == 'system_audit_log' ||
          _settingsSection == 'activity_logs' ||
          _settingsTitle.contains('Audit Log')) {
        return 'Search settings or ask AI...';
      }
      if (_settingsSection == 'shopify_connector' ||
          _settingsTitle.contains('Shopify Connector')) {
        return 'Search or ask AI...';
      }
      if (_settingsSection == 'integrations' ||
          _settingsTitle.contains('Integrations') ||
          _settingsSection == 'system_integration_sync' ||
          _settingsTitle.contains('Sync')) {
        return 'Search ThreadStock or ask AI...';
      }
      return 'Search settings, features or help...';
    }

    if (_selectedIndex == 1) {
      if (_inventoryTitle == 'Product details' ||
          _inventoryTitle == 'Inventory' ||
          _inventoryTitle == 'Variant Matrix Configurator' ||
          _inventoryTitle == 'Create New Product' ||
          _inventoryTitle == 'Add Product' ||
          _inventoryTitle == 'Stock Count Reconciliation' ||
          _inventoryTitle == 'Active Stock Count') {
        return 'Search product, SKU or barcode...';
      }
      if (_inventoryTitle == 'Locations') {
        return 'Search location, SKU or scan barcode...';
      }
      if (_inventoryTitle == 'Stock Ageing Report') {
        return 'Search analytics, products, or insights...';
      }
      return 'Search ThreadStock or ask AI...';
    }

    if (_selectedIndex == 7 &&
        (_aiStudioSubSection == 'ai_actions' ||
            _aiStudioTitle == 'AI Actions' ||
            _aiStudioTitle == 'AI Studio')) {
      return 'Search or ask ThreadStock AI...';
    }

    if (_selectedIndex == 4 && _transfersTitle == 'New Stock Transfer') {
      return 'Search product, SKU or location...';
    }

    if (_selectedIndex == 2 &&
        (_salesSubSection == 'returnExchange' ||
            _salesTitle == 'Return / Exchange')) {
      return 'Search product, SKU or customer...';
    }

    if ((_selectedIndex == 3 &&
            (_purchasingTitle == 'Return to Supplier' ||
                _purchasingTitle == 'POs / Returns')) ||
        (_selectedIndex == 4 &&
            (_transfersTitle == 'TR-1042' ||
                _transfersTitle == 'Active' ||
                _transfersTitle == 'Transfer Order'))) {
      return 'Search inventory, POs, actions...';
    }

    if (_selectedIndex == 6 &&
        (_insightsSubSection == 'report_studio' ||
            _insightsSubSection == 'weekly_sales_summary')) {
      return 'Search reports, templates or analytics...';
    }

    if (_selectedIndex == 6 && _insightsSubSection == 'suppliers') {
      return 'Search analytics, suppliers, or insights...';
    }

    if (_selectedIndex == 6 &&
        (_insightsSubSection == 'profitability' ||
            _insightsSubSection == 'locations' ||
            _insightsSubSection == 'forecast_accuracy' ||
            _insightsSubSection == 'dead_stock')) {
      return 'Search analytics, products, or insights...';
    }

    return 'Search ThreadStock or ask AI...';
  }

  final List<Widget> _pages = const [
    OverviewPage(),
    InventoryPage(),
    SalesPage(),
    PurchasingPage(),
    TransfersPage(),
    SuppliersPage(),
    InsightsPage(),
    AiStudioPage(),
    AutomationsPage(),
    SettingsPage(),
    ProfilePage(),
  ];

  Widget _buildActivePage() {
    if (_selectedIndex == 0) {
      return OverviewPage(
        initialMode: OverviewPageMode.operationalOverview,
        onTitleChanged: (title) {
          if (_overviewTitle != title) {
            _safeSetState(() {
              _overviewTitle = title;
            });
          }
        },
        onNavigateToIndex: (index) {
          _safeSetState(() => _selectedIndex = index);
        },
        onNavigateToSection: (index, {title, subSection}) {
          _safeSetState(() {
            _selectedIndex = index;
            if (index == 1) {
              if (subSection == 'history') {
                _inventoryTitle = 'Stock History';
              } else if (title != null) {
                _inventoryTitle = title;
              }
            } else if (index == 2) {
              if (title != null) _salesTitle = title;
              if (subSection != null) _salesSubSection = subSection;
            } else if (index == 3) {
              if (title != null) _purchasingTitle = title;
              if (subSection != null) _purchasingSubSection = subSection;
            } else if (index == 4) {
              if (title != null) _transfersTitle = title;
            }
          });
        },
      );
    }
    if (_selectedIndex == 1) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Inventory',
        requiredPermission: 'inventory.view',
      );
      if (authGuard != null) return authGuard;
      final InventoryPageMode invMode;
      switch (_inventoryTitle) {
        case 'Product details':
          invMode = InventoryPageMode.productDetails;
          break;
        case 'Inventory':
        case 'Stock Registry':
          invMode = InventoryPageMode.stockList;
          break;
        case 'Variant Matrix Configurator':
          invMode = InventoryPageMode.variantMatrix;
          break;
        case 'Create New Product':
        case 'Add Product':
          invMode = InventoryPageMode.createProduct;
          break;
        case 'Stock Count Reconciliation':
          invMode = InventoryPageMode.reconciliation;
          break;
        case 'Active Stock Count':
          invMode = InventoryPageMode.activeStockCount;
          break;
        case 'Labels':
          invMode = InventoryPageMode.labels;
          break;
        case 'Location Details':
        case 'SoHo Flagship Store':
          invMode = InventoryPageMode.locationDetails;
          break;
        case 'Locations':
          invMode = InventoryPageMode.locations;
          break;
        case 'New Adjustment':
        case 'Stock Adjustment':
        case 'Adjustments':
          invMode = InventoryPageMode.stockAdjustment;
          break;
        case 'Import Inventory':
          invMode = InventoryPageMode.uploadFile;
          break;
        case 'Map & Validate Data':
          invMode = InventoryPageMode.mapValidate;
          break;
        case 'Validate Rows':
          invMode = InventoryPageMode.validateRows;
          break;
        case 'Review & Import':
          invMode = InventoryPageMode.reviewImport;
          break;
        case 'Inventory Analytics':
          invMode = InventoryPageMode.analytics;
          break;
        case 'Damaged Stock & Quarantine':
        case 'Damaged Stock':
          invMode = InventoryPageMode.damagedStock;
          break;
        case 'Stock Ageing Report':
        case 'Inventory Ageing':
          invMode = InventoryPageMode.ageingReport;
          break;
        case 'Stock History & Audit Log':
        case 'Stock History':
          invMode = InventoryPageMode.stockHistory;
          break;
        default:
          invMode = InventoryPageMode.stockList;
          break;
      }
      return InventoryPage(
        businessId: CurrentBusinessService.instance.currentBusinessId,
        locationId: _selectedLocation == 'none' ? null : _selectedLocation,
        initialMode: invMode,
        onTitleChanged: (title) {
          if (_inventoryTitle != title) {
            _safeSetState(() {
              _inventoryTitle = title;
            });
          }
        },
        onReplenishProduct:
            ({
              required String productId,
              required String productName,
              String? sku,
              String? variantId,
              String? variantName,
              String? supplierId,
              String? supplierName,
              String? locationId,
              int? costPrice,
              int? available,
            }) {
              _safeSetState(() {
                _selectedIndex = 3; // Purchasing
                _purchasingTitle = 'Create Purchase Order';
                _purchasingSubSection = 'createPo';
                _purchasingInitialSupplierId = supplierId;
                _purchasingInitialSupplierName = supplierName;
                _purchasingInitialProductId = productId;
                _purchasingInitialProductName = productName;
                _purchasingInitialVariantId = variantId;
                _purchasingInitialVariantName = variantName;
                _purchasingInitialSku = sku;
                _purchasingInitialLocationId = locationId;
                _purchasingInitialCostPrice = costPrice;
                _purchasingInitialAvailable = available;
              });
            },
        onTransferProduct:
            ({
              required String productId,
              required String productName,
              String? sourceLocationName,
              String? destinationLocationName,
              String? sourceLocationId,
              String? destinationLocationId,
              String? variantId,
            }) {
              _safeSetState(() {
                _selectedIndex = 4; // Transfers
                _transfersTitle = 'New Stock Transfer';
              });
            },
      );
    }
    if (_selectedIndex == 2) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Sales',
        requiredPermission: 'sales.view',
      );
      if (authGuard != null) return authGuard;
      final salesMode = _salesSubSection == 'heldSales'
          ? SalesPageMode.heldSales
          : (_salesSubSection == 'invoice'
                ? SalesPageMode.invoice
                : (_salesSubSection == 'newSale'
                      ? SalesPageMode.newSale
                      : (_salesSubSection == 'customers'
                            ? SalesPageMode.customers
                            : (_salesSubSection == 'returnExchange'
                                  ? SalesPageMode.returnExchange
                                  : (_salesSubSection == 'overview'
                                        ? SalesPageMode.overview
                                        : SalesPageMode.analytics)))));
      return SalesPage(
        initialMode: salesMode,
        initialSaleId: '',
        onTitleChanged: (title) {
          if (_salesTitle != title) {
            _safeSetState(() {
              _salesTitle = title;
            });
          }
        },
        onModeRequested: (mode) {
          _safeSetState(() {
            if (mode == SalesPageMode.newSale) {
              _salesSubSection = 'newSale';
              _salesTitle = 'New Sale';
            } else if (mode == SalesPageMode.heldSales) {
              _salesSubSection = 'heldSales';
              _salesTitle = 'Held Sales';
            }
          });
        },
        onConfigureGst: () {
          _safeSetState(() {
            _selectedIndex = 9;
            _settingsTitle = 'Settings';
            _settingsSubtitle = 'Business Profile';
            _settingsSection = 'business_profile';
          });
        },
      );
    }
    if (_selectedIndex == 3) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Purchasing',
        requiredPermission: 'purchasing.view',
      );
      if (authGuard != null) return authGuard;
      final canViewPurchasing = AuthorizationService.instance.can(
        'purchasing.view',
      );
      final mode = !canViewPurchasing
          ? PurchasingViewMode.accessRestricted
          : (_purchasingSubSection == 'returnToSupplier'
                ? PurchasingViewMode.returnToSupplier
                : (_purchasingSubSection == 'accessRestricted'
                      ? PurchasingViewMode.accessRestricted
                      : (_purchasingSubSection == 'createPo'
                            ? PurchasingViewMode.createPo
                            : (_purchasingSubSection == 'poDetail'
                                  ? PurchasingViewMode.poDetail
                                  : PurchasingViewMode.overview))));
      return PurchasingPage(
        key: ValueKey('purchasing_page_$_purchasingSubSection'),
        initialMode: mode,
        initialPoNumber: '',
        initialSupplierId: _purchasingInitialSupplierId,
        initialSupplierName: _purchasingInitialSupplierName,
        initialProductId: _purchasingInitialProductId,
        initialProductName: _purchasingInitialProductName,
        initialVariantId: _purchasingInitialVariantId,
        initialVariantName: _purchasingInitialVariantName,
        initialSku: _purchasingInitialSku,
        initialLocationId: _purchasingInitialLocationId,
        initialCostPrice: _purchasingInitialCostPrice,
        initialAvailable: _purchasingInitialAvailable,
        onNavigateToDashboard: () {
          _safeSetState(() => _selectedIndex = 0);
        },
        onTitleChanged: (title) {
          if (_purchasingTitle != title) {
            _safeSetState(() {
              _purchasingTitle = title;
              // Keep subsection in sync when page internally navigates
              if (title == 'Return to Supplier') {
                _purchasingSubSection = 'returnToSupplier';
              } else if (title == 'Purchasing Settings') {
                _purchasingSubSection = 'accessRestricted';
              } else if (title == 'Create Purchase Order') {
                _purchasingSubSection = 'createPo';
              } else if (title.startsWith('PO ') || title.startsWith('PO-')) {
                _purchasingSubSection = 'poDetail';
              } else {
                _purchasingSubSection = 'overview';
              }
            });
          }
        },
      );
    }
    if (_selectedIndex == 4) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Stock Transfers',
        requiredPermission: 'transfers.view',
      );
      if (authGuard != null) return authGuard;
      final mode = (_transfersTitle == 'New Stock Transfer')
          ? TransfersViewMode.newTransfer
          : ((_transfersTitle == 'Receiving' ||
                    _transfersTitle == 'Inbound Logistics & Shipments')
                ? TransfersViewMode.receivingQueue
                : ((_transfersTitle == 'Receiving Workflow' ||
                          _transfersTitle == 'Receive Transfer TR-1042')
                      ? TransfersViewMode.receiveTransfer
                      : (_transfersTitle == 'Dispatch Transfer TR-1042'
                            ? TransfersViewMode.dispatchTransfer
                            : ((_transfersTitle == 'TR-1042' ||
                                      _transfersTitle == 'Active' ||
                                      _transfersTitle == 'Transfer Order')
                                  ? TransfersViewMode.orderDetail
                                  : TransfersViewMode.overview))));
      return TransfersPage(
        initialMode: mode,
        initialTransferId: 'TR-1042',
        onTitleChanged: (title) {
          if (_transfersTitle != title) {
            _safeSetState(() {
              _transfersTitle = title;
            });
          }
        },
        onNavigateToOverview: () {
          _safeSetState(() {
            _transfersTitle = 'Stock Transfers';
          });
        },
      );
    }
    if (_selectedIndex == 5) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Suppliers',
        requiredPermission: 'purchasing.manage',
      );
      if (authGuard != null) return authGuard;
      final mode =
          (_suppliersTitle == 'Partner Directory' ||
              _suppliersTitle == 'Partners & Manufacturers' ||
              _suppliersTitle == 'Suppliers')
          ? SuppliersViewMode.directory
          : SuppliersViewMode.profile;
      return SuppliersPage(
        initialMode: mode,
        supplierName: (mode == SuppliersViewMode.directory)
            ? ''
            : _suppliersTitle,
        onNavigateToPo: (poNumber) {
          _safeSetState(() {
            _selectedIndex = 3; // Purchasing
            _purchasingTitle = poNumber;
            _purchasingSubSection = 'poDetail';
          });
        },
        onNavigateToCreatePo: (supplierId, supplierName) {
          _safeSetState(() {
            _selectedIndex = 3; // Purchasing
            _purchasingTitle = 'Create Purchase Order';
            _purchasingSubSection = 'createPo';
            _purchasingInitialSupplierId = supplierId;
            _purchasingInitialSupplierName = supplierName;
          });
        },
        onTitleChanged: (title) {
          if (_suppliersTitle != title) {
            _safeSetState(() {
              _suppliersTitle = title;
            });
          }
        },
      );
    }
    if (_selectedIndex == 6) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Insights',
        requiredPermission: 'insights.view',
      );
      if (authGuard != null) return authGuard;
      final sub = _insightsSubSection.toLowerCase().trim();
      final title = _insightsTitle.trim();

      InsightsViewMode mode;
      if (sub == 'report_studio' || sub == 'reports' || title == 'Report Studio') {
        mode = InsightsViewMode.reportStudio;
      } else if (sub == 'weekly_sales_summary' || title == 'Weekly Sales Summary') {
        mode = InsightsViewMode.weeklySalesSummary;
      } else if (sub == 'restock_recommendation' || title == 'Restock Recommendation') {
        mode = InsightsViewMode.restockRecommendation;
      } else if (sub == 'shrinkage_investigation' || sub == 'investigation' || title == 'Shrinkage Investigation') {
        mode = InsightsViewMode.shrinkageInvestigation;
      } else if (sub == 'anomaly_center' || sub == 'anomalies' || title == 'Anomaly Center') {
        mode = InsightsViewMode.anomalyCenter;
      } else if (sub == 'dead_stock' || title == 'Dead Stock Analysis') {
        mode = InsightsViewMode.deadStock;
      } else if (sub == 'forecast_accuracy' || sub == 'forecasting' || title == 'Forecast Accuracy') {
        mode = InsightsViewMode.forecastAccuracy;
      } else if (sub == 'suppliers' || title == 'Supplier Performance') {
        mode = InsightsViewMode.supplierPerformance;
      } else if (sub == 'locations' || title == 'Location Comparison') {
        mode = InsightsViewMode.locationComparison;
      } else if (sub == 'profitability' || title == 'Profitability Analysis') {
        mode = InsightsViewMode.profitabilityAnalysis;
      } else {
        mode = InsightsViewMode.reportStudio;
      }

      return InsightsPage(
        key: ValueKey('insights_page_${mode.name}'),
        initialMode: mode,
        showScheduleDialogOnInit: false,
        onTitleChanged: (newTitle) {
          if (_insightsTitle != newTitle) {
            _safeSetState(() {
              _insightsTitle = newTitle;
              if (newTitle == 'Report Studio') {
                _insightsSubSection = 'report_studio';
              } else if (newTitle == 'Weekly Sales Summary') {
                _insightsSubSection = 'weekly_sales_summary';
              } else if (newTitle == 'Restock Recommendation') {
                _insightsSubSection = 'restock_recommendation';
              } else if (newTitle == 'Shrinkage Investigation') {
                _insightsSubSection = 'shrinkage_investigation';
              } else if (newTitle == 'Anomaly Center') {
                _insightsSubSection = 'anomaly_center';
              } else if (newTitle == 'Dead Stock Analysis') {
                _insightsSubSection = 'dead_stock';
              } else if (newTitle == 'Forecast Accuracy') {
                _insightsSubSection = 'forecast_accuracy';
              } else if (newTitle == 'Supplier Performance') {
                _insightsSubSection = 'suppliers';
              } else if (newTitle == 'Location Comparison') {
                _insightsSubSection = 'locations';
              } else if (newTitle == 'Profitability Analysis') {
                _insightsSubSection = 'profitability';
              }
            });
          }
        },
        onNavigateToAutomations: () {
          _safeSetState(() => _selectedIndex = 8);
        },
        onNavigateToInventory: () {
          _safeSetState(() => _selectedIndex = 1);
        },
        onNavigateToPurchasing: () {
          _safeSetState(() => _selectedIndex = 3);
        },
        onNavigateToSuppliers: () {
          _safeSetState(() {
            _selectedIndex = 5;
            _suppliersTitle = 'Partner Directory';
          });
        },
      );
    }
    if (_selectedIndex == 7) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'AI Studio',
        requiredPermission: 'insights.view',
      );
      if (authGuard != null) return authGuard;
      final mode =
          (_aiStudioSubSection == 'demand_forecast' ||
              _aiStudioTitle == 'Demand Forecast')
          ? AiStudioViewMode.demandForecast
          : ((_aiStudioSubSection == 'ai_history' ||
                    _aiStudioTitle == 'AI History')
                ? AiStudioViewMode.aiHistory
                : ((_aiStudioSubSection == 'proposal_detail' ||
                          _aiStudioTitle == 'Proposal Detail')
                      ? AiStudioViewMode.proposalDetail
                      : ((_aiStudioSubSection == 'ai_actions' ||
                                _aiStudioTitle == 'AI Actions' ||
                                _aiStudioTitle == 'AI Studio')
                            ? AiStudioViewMode.aiActions
                            : AiStudioViewMode.demandForecast)));
      return AiStudioPage(
        key: ValueKey(mode),
        initialMode: mode,
        locationId: _selectedLocation,
        onTitleChanged: (title) {
          if (_aiStudioTitle != title) {
            _safeSetState(() {
              _aiStudioTitle = title;
              if (title == 'Demand Forecast') {
                _aiStudioSubSection = 'demand_forecast';
              } else if (title == 'AI History') {
                _aiStudioSubSection = 'ai_history';
              } else if (title == 'Proposal Detail') {
                _aiStudioSubSection = 'proposal_detail';
              } else if (title == 'AI Actions' || title == 'AI Studio') {
                _aiStudioSubSection = 'ai_actions';
              }
            });
          }
        },
        onNavigateToIndex: (index) {
          _safeSetState(() => _selectedIndex = index);
        },
      );
    }
    if (_selectedIndex == 9) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Settings',
        requiredPermission: 'settings.view',
      );
      if (authGuard != null) return authGuard;
      return SettingsPage(
        initialSection: _settingsSection,
        onSubNavChanged: (title, subtitle) {
          if (_settingsTitle != title || _settingsSubtitle != subtitle) {
            _safeSetState(() {
              _settingsTitle = title;
              _settingsSubtitle = subtitle;
              if (title == 'Settings Search' ||
                  title == 'Settings' ||
                  title == 'System Settings') {
                _settingsSection = 'settings_search';
              } else if (title == 'Add Location') {
                _settingsSection = 'add_location';
              } else if (title == 'Locations') {
                _settingsSection = 'locations';
              } else if (title == 'Business Profile') {
                _settingsSection = 'business_profile';
              } else if (title == 'Taxes & Currency') {
                _settingsSection = 'taxes_currency';
              } else if (title == 'Document Settings') {
                _settingsSection = 'documents_templates';
              } else if (title == 'Team & Access' ||
                  title == 'Team Directory') {
                _settingsSection = 'team_directory';
              } else if (title == 'Roles & Permissions') {
                _settingsSection = 'roles_permissions';
              } else if (title == 'Settings > Notification Settings' ||
                  title == 'Notification Preferences' ||
                  title == 'Notification Settings') {
                _settingsSection = 'notification_settings';
              } else if (title == 'Settings > Barcode & Printing' ||
                  title == 'Barcode & Printing') {
                _settingsSection = 'barcode_printing';
              } else if (title == 'Settings > Inventory Rules' ||
                  title == 'Inventory Rules') {
                _settingsSection = 'inventory_rules';
              } else if (title.contains('Purchasing Defaults') ||
                  title == 'Purchasing') {
                _settingsSection = 'purchasing_defaults';
              }
            });
          }
        },
      );
    }
    if (_selectedIndex == 10) {
      return ProfilePage(
        onConfigureNotifications: () {
          _safeSetState(() {
            _selectedIndex = 9;
            _settingsTitle = 'Preferences';
          });
        },
      );
    }
    if (_selectedIndex == 11 ||
        _selectedIndex == 12 ||
        _selectedIndex == 13 ||
        _selectedIndex == 14) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Catalog Setup',
        requiredPermission: 'inventory.manage',
      );
      if (authGuard != null) return authGuard;
      final tab = _selectedIndex == 11
          ? CatalogTab.categories
          : (_selectedIndex == 12
                ? CatalogTab.collections
                : (_selectedIndex == 13
                      ? CatalogTab.brands
                      : CatalogTab.attributes));
      return CatalogManagerPage(
        key: ValueKey(tab),
        initialTab: tab,
        onTabChanged: (newTab) {
          final targetIndex = 11 + newTab.index;
          if (_selectedIndex != targetIndex) {
            _safeSetState(() {
              _selectedIndex = targetIndex;
            });
          }
        },
      );
    }
    if (_selectedIndex == 8) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Automations',
        requiredPermission: 'settings.manage',
      );
      if (authGuard != null) return authGuard;
      return AutomationsPage(
        initialMode: AutomationsViewMode.createAutomation,
        onTitleChanged: (title) {
          if (_automationsTitle != title) {
            _safeSetState(() => _automationsTitle = title);
          }
        },
      );
    }
    if (_selectedIndex == 15) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Customers',
        requiredPermission: 'customers.view',
      );
      if (authGuard != null) return authGuard;
      return SalesPage(
        initialMode: SalesPageMode.customers,
        onTitleChanged: (title) {
          if (_salesTitle != title) {
            _safeSetState(() {
              _salesTitle = title;
            });
          }
        },
      );
    }
    if (_selectedIndex == 16) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Team & Access',
        requiredPermission: 'team.view',
      );
      if (authGuard != null) return authGuard;
      return SettingsPage(
        initialSection: 'team_directory',
        onSubNavChanged: (title, subtitle) {
          if (_settingsTitle != title || _settingsSubtitle != subtitle) {
            _safeSetState(() {
              _settingsTitle = title;
              _settingsSubtitle = subtitle;
            });
          }
        },
      );
    }
    return _pages[_selectedIndex < _pages.length ? _selectedIndex : 0];
  }

  Widget? _checkAuthorizationAccess({
    required String resource,
    required String requiredPermission,
  }) {
    final auth = AuthorizationService.instance;
    if (auth.hasLoadError && !auth.isLoaded) {
      return _buildAuthorizationErrorPage(
        resource: resource,
        onRetry: () => auth.refreshAuthorization(forceRefresh: true),
      );
    }
    if (auth.isLoading && !auth.isLoaded) {
      return _buildAuthorizationLoadingPage(resource: resource);
    }
    if (!auth.can(requiredPermission)) {
      return _buildAccessDeniedPage(
        resource: resource,
        requiredPermission: requiredPermission,
      );
    }
    return null;
  }

  Widget _buildAuthorizationLoadingPage({required String resource}) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFB37B42)),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Verifying Access',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Checking permissions for $resource...',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAuthorizationErrorPage({
    required String resource,
    required VoidCallback onRetry,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFDE8E8),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFF8B4B4),
                    width: 1.5,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 32,
                    color: Color(0xFFC81E1E),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Authorization Unavailable',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Unable to verify permissions for $resource due to a connection error.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  'Retry Verification',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1B18),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAccessDeniedPage({
    required String resource,
    required String requiredPermission,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF3E8),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFF2E7D5),
                    width: 1.5,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 32,
                    color: Color(0xFF8D6433),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Access Restricted',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                "You don't have permission to view $resource.",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  _safeSetState(() {
                    _selectedIndex = 0;
                    _overviewTitle = 'Overview';
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1B18),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  'Return to Overview',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 80,
            height: 10,
            decoration: BoxDecoration(
              color: const Color(0xFFEBE2D5).withOpacity(0.6),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < 4; i++) ...[
            Container(
              height: 38,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F3ED),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFEADBCA).withOpacity(0.5),
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2D6C5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 90 + (i % 2) * 30.0,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2D6C5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openCommandPalette() {
    CommandPaletteDialog.show(
      context,
      initialQuery: '',
      onNavigateToIndex: (index) {
        setState(() => _selectedIndex = index);
      },
      onNavigateToSalesMode: (mode) {
        setState(() {
          _selectedIndex = 2;
          _salesSubSection = mode;
        });
      },
      onNavigateToInventoryMode: (title) {
        setState(() {
          _selectedIndex = 1;
          _inventoryTitle = title;
        });
      },
      onNavigateToSettingsSection: (sec) {
        setState(() {
          _selectedIndex = 9;
          _settingsSection = sec;
        });
      },
    );
  }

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
      child: Scaffold(
        body: Row(
          children: [
            // Left ThreadStock Desktop Sidebar
            _buildSidebar(),

            // Main Workspace Area with Background Texture
            Expanded(
              child: Container(
                color: const Color(0xFFF6F1EA),
                child: Stack(
                  children: [
                    // Atmospheric Silk & Sunlight Background (30% Opacity)
                    Positioned.fill(
                      child: Opacity(
                        opacity: 0.30,
                        child: Image.asset(
                          'Assets/Desktop_Background.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),

                    // Foreground Content: Top Bar + Active Page
                    Column(
                      children: [
                        // Top Navigation Bar
                        _buildTopBar(),

                        // Active View with Activity Drawer overlay
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(child: _buildActivePage()),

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
    );
  }

  // Left Sidebar matching ThreadStock Luxury Aesthetic
  Widget _buildSidebar() {
    return Container(
      width: context.responsiveSidebarWidth,
      decoration: const BoxDecoration(
        color: Color(0xFFFAF7F2),
        border: Border(right: BorderSide(color: Color(0xFFEBE2D5), width: 1.0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand Monogram + Logo
          Padding(
            padding: EdgeInsets.only(
              left: context.isCompactDesktop ? 16 : 20,
              top: 22,
              bottom: 22,
              right: context.isCompactDesktop ? 12 : 18,
            ),
            child: Row(
              children: [
                ListenableBuilder(
                  listenable: _sidebarLogoChanges,
                  builder: (context, _) {
                    final businessId =
                        CurrentBusinessService.instance.currentBusinessId;
                    final canReadLogo =
                        _canReadSidebarLogo(businessId) ||
                        AppRouter.authOverrideForTesting == true;
                    final logoUrl = canReadLogo && businessId != null
                        ? AppPreferencesService.instance.getCompanyLogoUrl(
                            businessId,
                          )
                        : null;
                    return SafeImage(
                      source: logoUrl ?? 'Assets/logo_mark.png',
                      height: context.isCompactDesktop ? 30 : 34,
                      width: context.isCompactDesktop ? 30 : 34,
                      fit: BoxFit.contain,
                      borderRadius: BorderRadius.circular(4),
                    );
                  },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      (_resolvedWorkspaceName != null &&
                              _resolvedWorkspaceName!.isNotEmpty)
                          ? _resolvedWorkspaceName!.toUpperCase()
                          : 'THREADSTOCK',
                      style: GoogleFonts.montserrat(
                        fontSize: 15,
                        letterSpacing: 15 * 0.20,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1A1816),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Navigation Links
          Expanded(
            child: !AuthorizationService.instance.isLoaded
                ? _buildSidebarSkeleton()
                : SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: _buildSidebarSections(),
                  ),
          ),

          // Bottom Settings & Profile Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: Color(0xFFEBE2D5), width: 1.0),
              ),
            ),
            child: Column(
              children: [
                if (!AuthorizationService.instance.isLoaded) ...[
                  Container(
                    height: 36,
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F3ED),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ] else ...[
                  if (AuthorizationService.instance.can('team.view')) ...[
                    _buildNavItem(
                      index: 16,
                      label: 'Team',
                      icon: Icons.badge_outlined,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (AuthorizationService.instance.can('settings.view')) ...[
                    _buildNavItem(
                      index: 9,
                      label: 'Settings',
                      icon: Icons.settings_outlined,
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                PopupMenuButton<String>(
                  tooltip: 'User menu',
                  offset: const Offset(0, -98),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: Color(0xFFEADBCA)),
                  ),
                  onSelected: (val) async {
                    if (val == 'profile') {
                      setState(() => _selectedIndex = 10);
                    } else if (val == 'shortcuts') {
                      KeyboardShortcutsDialog.show(context);
                    } else if (val == 'switch_business') {
                      if (_accessibleBusinessesError != null) {
                        debugPrint(
                          '[AppShell] Opening switch dialog after load error: $_accessibleBusinessesError',
                        );
                      }
                      if (_selectedIndex == 10 &&
                          (ProfilePage.checkUnsavedChanges?.call() ?? false)) {
                        final shouldDiscard =
                            await ProfilePage.confirmDiscardChanges?.call(context);
                        if (shouldDiscard != true) return;
                      }
                      if (!mounted) return;
                      SwitchBusinessDialog.show(
                        context,
                        onBusinessSelected: _handleBusinessSwitch,
                      );
                    } else if (val == 'sign_out') {
                      debugPrint('[Logout] tapped');
                      debugPrint('[Logout] calling Supabase signOut');
                      await AuthService.instance.signOut();
                      debugPrint('[Logout] Supabase signOut returned');
                    }
                  },
                  itemBuilder: (context) => [
                    if (_accessibleBusinessesState ==
                            AccessibleBusinessesState.failure ||
                        (_accessibleBusinessesState ==
                                AccessibleBusinessesState.success &&
                            _accessibleBusinessCount > 1)) ...[
                      PopupMenuItem<String>(
                        value: 'switch_business',
                        height: 38,
                        child: Row(
                          children: [
                            Icon(
                              Icons.apartment_rounded,
                              size: 17,
                              color: _accessibleBusinessesState ==
                                      AccessibleBusinessesState.failure
                                  ? const Color(0xFFC04438)
                                  : const Color(0xFF8D6433),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _accessibleBusinessesState ==
                                      AccessibleBusinessesState.failure
                                  ? 'Switch Business (Retry)'
                                  : 'Switch Business',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(height: 1),
                    ],
                    PopupMenuItem<String>(
                      value: 'profile',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            size: 17,
                            color: Color(0xFF5E574E),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'My Profile',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    PopupMenuItem<String>(
                      value: 'shortcuts',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.keyboard_outlined,
                            size: 17,
                            color: Color(0xFF5E574E),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Keyboard Shortcuts',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    PopupMenuItem<String>(
                      value: 'sign_out',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.logout_rounded,
                            size: 17,
                            color: Color(0xFF9E4738),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Sign Out',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF9E4738),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Container(
                              decoration: const BoxDecoration(
                                color: Color(0xFF8D7B38),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _resolvedUserInitials ?? 'TS',
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _resolvedUserName ?? 'Owner',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _resolvedUsername != null
                                    ? '@$_resolvedUsername'
                                    : (_resolvedWorkspaceName ?? 'Workspace'),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF7E766B),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.unfold_more_rounded,
                          size: 16,
                          color: Color(0xFF9E958A),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarSections() {
    final auth = AuthorizationService.instance;
    final allowedItems = _navItems.where((item) {
      if (item.permission == null) return true;
      if (auth.isLoading && !auth.isLoaded) {
        return true;
      }
      return auth.can(item.permission!);
    }).toList();

    final Map<String, List<AppNavItemConfig>> grouped = {};
    for (final item in allowedItems) {
      grouped.putIfAbsent(item.section, () => []).add(item);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in grouped.entries) ...[
          if (entry.key != 'WORKSPACE') ...[
            const SizedBox(height: 14),
            _buildSectionHeader(entry.key),
          ],
          for (final item in entry.value) ...[
            _buildNavItem(
              index: item.index,
              label: item.label,
              icon: item.icon,
            ),
            const SizedBox(height: 2),
          ],
        ],
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 8, top: 4),
      child: Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 11,
          letterSpacing: 0.9,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF8E867B),
        ),
      ),
    );
  }

  Future<void> _handleNavSelection(int index) async {
    if (_selectedIndex == index) return;
    if (_selectedIndex == 10 &&
        (ProfilePage.checkUnsavedChanges?.call() ?? false)) {
      final shouldDiscard =
          await ProfilePage.confirmDiscardChanges?.call(context);
      if (shouldDiscard != true) return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selectedIndex = index;
      _hoveredNavIndex = null;
      _focusedNavIndex = null;
      if (index == 1) {
        _inventoryTitle = 'Inventory';
      }
      if (index == 2) {
        _salesSubSection = 'overview';
        _salesTitle = 'Sales';
      }
      if (index == 5) {
        _suppliersTitle = 'Partner Directory';
      }
      if (index == 6) {
        _insightsTitle = 'Report Studio';
        _insightsSubSection = 'report_studio';
      }
      if (index == 9) {
        _settingsSection = 'settings_search';
        _settingsTitle = 'Settings Search';
        _settingsSubtitle = '';
      }
      if (index == 15) {
        _salesSubSection = 'customers';
        _salesTitle = 'Customers';
      }
      if (index == 16) {
        _settingsSection = 'team_directory';
        _settingsTitle = 'Team & Access';
        _settingsSubtitle = '';
      }
    });
  }

  Widget _buildNavItem({
    required int index,
    required String label,
    required IconData icon,
  }) {
    final isActive =
        _selectedIndex == index || (index == 9 && _selectedIndex == 10);
    final isHovered = !isActive && _hoveredNavIndex == index;
    final isFocused = !isActive && _focusedNavIndex == index;

    // Visual Hierarchy:
    // ACTIVE: Warm cream/taupe surface, luxury gold/brown text and icon (FontWeight.w600), distinct border
    // HOVER: Very subtle warm ivory/neutral tint (NOT gold!), dark neutral text (FontWeight.w500), transparent border (NO card border!)
    // FOCUSED: Very subtle neutral tint with dedicated focus ring outline (FontWeight.w500)
    // NORMAL: Transparent background, subdued neutral text/icon (FontWeight.w400), transparent border
    final Color backgroundColor;
    final Color textColor;
    final Color iconColor;
    final FontWeight fontWeight;
    final Border border;

    if (isActive) {
      backgroundColor = AppShell.navActiveBackgroundColor;
      textColor = AppShell.navActiveTextColor;
      iconColor = AppShell.navActiveIconColor;
      fontWeight = FontWeight.w600;
      border = Border.all(color: AppShell.navActiveBorderColor, width: 1.0);
    } else if (isHovered) {
      backgroundColor = AppShell.navHoverBackgroundColor;
      textColor = const Color(0xFF2A231A);
      iconColor = const Color(0xFF4C453C);
      fontWeight = FontWeight.w500;
      border = Border.all(color: Colors.transparent, width: 1.0);
    } else if (isFocused) {
      backgroundColor = const Color(0x33EDE6DA);
      textColor = const Color(0xFF2A231A);
      iconColor = const Color(0xFF4C453C);
      fontWeight = FontWeight.w500;
      border = Border.all(color: AppShell.navFocusBorderColor, width: 1.0);
    } else {
      backgroundColor = Colors.transparent;
      textColor = const Color(0xFF4C453C);
      iconColor = const Color(0xFF635C53);
      fontWeight = FontWeight.w400;
      border = Border.all(color: Colors.transparent, width: 1.0);
    }

    return Focus(
      onFocusChange: (hasFocus) {
        if (!mounted) return;
        setState(() {
          if (hasFocus) {
            _focusedNavIndex = index;
          } else if (_focusedNavIndex == index) {
            _focusedNavIndex = null;
          }
        });
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.space)) {
          _handleNavSelection(index);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!mounted) return;
          if (_hoveredNavIndex != index) {
            setState(() => _hoveredNavIndex = index);
          }
        },
        onExit: (_) {
          if (!mounted) return;
          if (_hoveredNavIndex == index) {
            setState(() => _hoveredNavIndex = null);
          }
        },
        child: InkWell(
          key: ValueKey('nav_item_$index'),
          onTap: () => _handleNavSelection(index),
          borderRadius: BorderRadius.circular(8),
          canRequestFocus: false,
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          splashColor: const Color(0x10B37B42),
          highlightColor: const Color(0x08B37B42),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: backgroundColor,
              border: border,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                if (index == 7)
                  Container(
                    width: 20,
                    height: 18,
                    decoration: BoxDecoration(
                      color: isActive
                          ? AppShell.navActiveIconColor
                          : const Color(0xFF8E867B),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'AI',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  Icon(icon, size: 19, color: iconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: fontWeight,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Top Bar with responsive desktop layout
  Widget _buildTopBar() {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: context.responsiveHorizontalMargin,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.48),
            border: const Border(
              bottom: BorderSide(color: Color(0xFFEADBCA), width: 1.0),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.02),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Left: Page Title + Divider + Location Dropdown
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_selectedIndex == 3 &&
                          (_purchasingSubSection == 'returnToSupplier' ||
                              _purchasingTitle == 'Return to Supplier'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Purchasing',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              button: true,
                              label: 'Navigate to POs and Returns',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_pos_returns'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'POs / Returns',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              label: 'Current page: Return to Supplier',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'Return to Supplier',
                                  key: const ValueKey(
                                    'breadcrumb_return_to_supplier',
                                  ),
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingTitle == 'POs / Returns')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Purchasing',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              label: 'Current page: POs / Returns',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'POs / Returns',
                                  key: const ValueKey('breadcrumb_pos_returns'),
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 4 &&
                          _transfersTitle == 'New Stock Transfer')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() => _transfersTitle = 'Stock Transfers');
                              },
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'New Stock Transfer',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Inter-Location Replenishment Ledger',
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 13.5,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Color(0xFF64748B),
                                ),
                              ],
                            ),
                          ],
                        )
                      else if (_selectedIndex == 4 &&
                          (_transfersTitle == 'Receiving' ||
                              _transfersTitle ==
                                  'Inbound Logistics & Shipments' ||
                              _transfersTitle == 'Receiving Workflow' ||
                              _transfersTitle == 'Receive Transfer TR-1042' ||
                              _transfersTitle == 'Dispatch Transfer TR-1042' ||
                              _transfersTitle == 'TR-1042' ||
                              _transfersTitle == 'Active' ||
                              _transfersTitle == 'Transfer Order'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() => _transfersTitle = 'Stock Transfers');
                              },
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            if (_transfersTitle == 'Receiving' ||
                                _transfersTitle ==
                                    'Inbound Logistics & Shipments') ...[
                              InkWell(
                                onTap: () {
                                  setState(() => _transfersTitle = 'Receiving');
                                },
                                child: Text(
                                  'Receiving',
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 13.5,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Inbound Logistics & Shipments',
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Color(0xFF64748B),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_transfersTitle ==
                                    'Receiving Workflow' ||
                                _transfersTitle ==
                                    'Receive Transfer TR-1042') ...[
                              Text(
                                'Receiving Workflow',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _currentLocationDisplay,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Color(0xFF64748B),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Text(
                                _transfersTitle == 'Dispatch Transfer TR-1042'
                                    ? 'Prepare'
                                    : 'Active',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _transfersTitle == 'Dispatch Transfer TR-1042'
                                    ? 'Dispatch Transfer TR-1042'
                                    : 'TR-1042',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ],
                        )
                      else if (_selectedIndex == 5)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                setState(
                                  () => _suppliersTitle = 'Partner Directory',
                                );
                              },
                              child: Text(
                                'Suppliers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _suppliersTitle,
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 8)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Automations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _automationsTitle,
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'shrinkage_investigation' ||
                              _insightsSubSection == 'investigation'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _insightsSubSection = 'anomaly_center';
                                  _insightsTitle = 'Anomaly Center';
                                });
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Insights',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _insightsSubSection = 'anomaly_center';
                                  _insightsTitle = 'Anomaly Center';
                                });
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Anomalies',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Shrinkage Investigation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'anomaly_center' ||
                              _insightsSubSection == 'anomalies'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Intelligence',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Anomaly Center',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7 &&
                          (_aiStudioSubSection == 'proposal_detail' ||
                              _aiStudioTitle == 'Proposal Detail'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Proposal Detail',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 16 : 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7 &&
                          (_aiStudioSubSection == 'demand_forecast' ||
                              _aiStudioTitle == 'Demand Forecast' ||
                              _aiStudioSubSection == 'ai_history' ||
                              _aiStudioTitle == 'AI History' ||
                              _aiStudioSubSection == 'ai_actions' ||
                              _aiStudioTitle == 'AI Actions' ||
                              _aiStudioTitle == 'AI Studio'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'AI Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 16 : 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'AI Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Forecasts',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Demand Forecast',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex >= 11 && _selectedIndex <= 14)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Catalog Setup',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _selectedIndex == 11
                                  ? 'Categories'
                                  : (_selectedIndex == 12
                                        ? 'Collections'
                                        : (_selectedIndex == 13
                                              ? 'Brands'
                                              : 'Attributes')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Overview',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Product details')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Product details',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Variant Matrix Configurator')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'Add Product',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Add Product',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Matrix Setup',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Create New Product' ||
                              _inventoryTitle == 'Add Product'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Add Product',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Stock Count Reconciliation')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Stock Count Reconciliation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Q3 Full Inventory Count — Audit Workspace',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Active Stock Count')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Active Stock Count',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Q3 Full Inventory Count — Zone A',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 9 &&
                          (_settingsSection == 'roles_permissions' ||
                              _settingsTitle == 'Roles & Permissions'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _settingsSection = 'system_settings';
                                _settingsTitle = 'System Settings';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Settings',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Roles & Permissions',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currentLocationDisplay,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 9 &&
                          (_settingsSection == 'team_directory' ||
                              _settingsTitle == 'Team & Access'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Settings',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFE2E8F0),
                            ),
                            const SizedBox(width: 14),
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _selectedIndex = 9;
                                  _settingsSection = 'locations';
                                  _settingsTitle = 'Locations';
                                });
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currentLocationDisplay,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF475569),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Labels')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '/',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Labels',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'All Locations',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Location Details' ||
                              _inventoryTitle == 'SoHo Flagship Store'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Locations'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Locations',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'Location Details',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Location Details',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Inventory',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Locations')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Locations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currentLocationDisplay,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'New Adjustment' ||
                              _inventoryTitle == 'Stock Adjustment' ||
                              _inventoryTitle == 'Adjustments'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'New Adjustment',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Adjustments',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'New Adjustment',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'All Locations',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Import Inventory')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Import Inventory',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Map & Validate Data')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'Import Inventory',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Import Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Map & Validate Data',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Validate Rows')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'Map & Validate Data',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Map & Validate',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Validate Rows',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Review & Import')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(
                                () => _inventoryTitle = 'Validate Rows',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Validate Rows',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Review & Import',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Damaged Stock & Quarantine' ||
                              _inventoryTitle == 'Damaged Stock'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Damaged Stock & Quarantine',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Stock Ageing Report' ||
                              _inventoryTitle == 'Inventory Ageing'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Stock Ageing Report',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Inventory Analytics')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Inventory Analytics',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'newSale')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _salesSubSection = 'overview';
                                _salesTitle = 'Sales';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'New Sale',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          (_salesSubSection == 'returnExchange' ||
                              _salesTitle == 'Return / Exchange'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _salesSubSection = 'overview';
                                _salesTitle = 'Sales';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Return / Exchange',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'customers')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Customers',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'heldSales')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Held Sales',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'invoice')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Sale Invoice',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesTitle == 'Sales Analytics')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sales Analytics',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              'All India Operations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF6B6358),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sales',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'createPo')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _purchasingSubSection = 'overview';
                                _purchasingTitle = 'Purchase Orders';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Purchasing',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Create Purchase Order',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'poDetail')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                _purchasingSubSection = 'overview';
                                _purchasingTitle = 'Purchase Orders';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Purchasing',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'PO Details',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'weekly_sales_summary' ||
                              _insightsTitle == 'Weekly Sales Summary'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: const ValueKey('breadcrumb_insights_to_report_studio'),
                              onTap: () => setState(() {
                                _insightsSubSection = 'report_studio';
                                _insightsTitle = 'Report Studio';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Report Studio',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Weekly Sales Summary',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'report_studio' ||
                              _insightsTitle == 'Report Studio'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Report Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          _insightsSubSection == 'dead_stock')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Dead Stock Analysis',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              'Stockage Age > 90 Days',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF355E82),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'restock_recommendation' ||
                              _insightsTitle == 'Restock Recommendation'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: const ValueKey('breadcrumb_restock_to_report_studio'),
                              onTap: () => setState(() {
                                _insightsSubSection = 'report_studio';
                                _insightsTitle = 'Report Studio';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Report Studio',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Restock Recommendation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                            const SizedBox(width: 10),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'profitability' ||
                              _insightsSubSection == 'locations' ||
                              _insightsSubSection == 'suppliers' ||
                              _insightsSubSection == 'forecast_accuracy'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Intelligence Hub',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              _insightsSubSection == 'locations'
                                  ? 'Location Comparison'
                                  : (_insightsSubSection == 'suppliers'
                                        ? 'Supplier Performance'
                                        : (_insightsSubSection ==
                                                  'forecast_accuracy'
                                              ? 'Forecast Accuracy'
                                              : 'Profitability Analysis')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF6B6358),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'returnToSupplier')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing_alt'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Purchasing',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              button: true,
                              label: 'Navigate to POs and Returns',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_pos_returns_alt'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'POs / Returns',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              label: 'Current page: Return to Supplier',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'Return to Supplier',
                                  key: const ValueKey(
                                    'breadcrumb_return_to_supplier_alt',
                                  ),
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 4 &&
                          _transfersTitle == 'New Stock Transfer')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _transfersTitle = 'Transfers'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'New Stock Transfer',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 5 &&
                          _suppliersTitle == 'Partner Directory')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(
                                () => _suppliersTitle = 'Partner Directory',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Suppliers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Partner Directory',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 8)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(
                                () => _catalogSubSection = 'categories',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Catalog Manager',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _catalogSubSection == 'brands'
                                  ? 'Brands'
                                  : (_catalogSubSection == 'collections'
                                        ? 'Collections'
                                        : (_catalogSubSection == 'attributes'
                                              ? 'Attributes'
                                              : 'Categories')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else ...[
                        (_selectedIndex == 9 && _settingsTitle.contains(' > '))
                            ? _buildSettingsBreadcrumbTitle()
                            : Text(
                                _selectedIndex == 9
                                    ? _settingsTitle
                                    : _getPageTitle(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ThreadStockTypography.shellTitle(
                                  context,
                                ),
                              ),
                        if (!(_selectedIndex == 9 &&
                            _settingsTitle.contains(' > '))) ...[
                          const SizedBox(width: 14),
                          Container(
                            width: 1,
                            height: 20,
                            color: const Color(0xFFDCD2C3),
                          ),
                          const SizedBox(width: 14),
                        ],
                      ],
                      if (_selectedIndex == 9 &&
                          _settingsSection != 'system_settings' &&
                          _settingsSection != 'settings_search' &&
                          _settingsSection != 'data_retention' &&
                          _settingsSection != 'taxes_currency' &&
                          _settingsSection != 'documents_templates' &&
                          _settingsSection != 'team_directory' &&
                          _settingsSection != 'roles_permissions' &&
                          _settingsSection != 'edit_role' &&
                          _settingsSection != 'security_sso' &&
                          _settingsSection != 'security' &&
                          _settingsSection != 'sales_channels' &&
                          _settingsSection != 'integrations' &&
                          _settingsSection != 'shopify_connector' &&
                          _settingsSection != 'notification_settings' &&
                          _settingsSection != 'notifications_schema' &&
                          _settingsSection != 'barcode_printing' &&
                          _settingsSection != 'barcode' &&
                          _settingsSection != 'inventory_rules' &&
                          _settingsSection != 'rules' &&
                          _settingsSection != 'purchasing_defaults' &&
                          _settingsSection != 'purchasing' &&
                          _settingsSection != 'transfer_settings' &&
                          _settingsSection != 'transfer_defaults' &&
                          _settingsSection != 'import_export' &&
                          _settingsSection != 'import_export_studio' &&
                          _settingsSection != 'import_export_center' &&
                          _settingsSection != 'api_webhooks' &&
                          _settingsSection != 'webhooks' &&
                          _settingsSection != 'api' &&
                          _settingsSection != 'audit_log' &&
                          _settingsSection != 'system_audit_log' &&
                          _settingsSection != 'activity_logs' &&
                          !_settingsTitle.contains(' > '))
                        ThreadStockDropdown<String>(
                          value: _settingsSection,
                          isBorderless: true,
                          menuWidth: 260,
                          triggerLabel: (item) {
                            if (_settingsSection == 'system_settings') {
                              return 'Settings';
                            }
                            if (_settingsSection == 'add_location') {
                              return 'Settings → Locations → Add Location';
                            }
                            return 'Settings > ${item.title}';
                          },
                          items: const [
                            ThreadStockDropdownItem(
                              value: 'system_settings',
                              title: 'System Settings',
                              subtitle: 'Overview & Hub',
                              icon: Icons.settings_suggest_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'add_location',
                              title: 'Add Location',
                              subtitle: 'New Operational Node',
                              icon: Icons.add_business_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'locations',
                              title: 'Locations',
                              subtitle: 'Stores & Warehouses',
                              icon: Icons.storefront_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'business_profile',
                              title: 'Business Profile',
                              subtitle: 'Identity & Registry',
                              icon: Icons.business_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'taxes_currency',
                              title: 'Taxes & Currency',
                              subtitle: 'Fiscal & Localization',
                              icon: Icons.toll_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'documents_templates',
                              title: 'Document Settings',
                              subtitle: 'Sequences & PDF Layout',
                              icon: Icons.description_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'team_directory',
                              title: 'Team & Access',
                              subtitle: 'Staff & Roles',
                              icon: Icons.people_outline_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'roles_permissions',
                              title: 'Roles & Permissions',
                              subtitle: 'Access Matrix',
                              icon: Icons.admin_panel_settings_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'security_sso',
                              title: 'Security',
                              subtitle: 'SSO & Access Rules',
                              icon: Icons.security_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'sales_channels',
                              title: 'Sales Channels',
                              subtitle: 'Physical & Online POS',
                              icon: Icons.point_of_sale_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'integrations',
                              title: 'Integrations',
                              subtitle: 'APIs & Ecosystem',
                              icon: Icons.extension_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'notification_settings',
                              title: 'Notification Settings',
                              subtitle: 'Alerts & Channels',
                              icon: Icons.notifications_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'barcode_printing',
                              title: 'Barcode & Printing',
                              subtitle: 'Hardware & Labels',
                              icon: Icons.print_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'inventory_rules',
                              title: 'Inventory Rules',
                              subtitle: 'Thresholds & Reordering',
                              icon: Icons.inventory_2_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'purchasing_defaults',
                              title: 'Purchasing Defaults',
                              subtitle: 'Terms & Approvals',
                              icon: Icons.shopping_cart_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'transfer_settings',
                              title: 'Transfer Settings',
                              subtitle: 'Workflows & Transit',
                              icon: Icons.swap_horiz_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'import_export',
                              title: 'Import / Export Center',
                              subtitle: 'Data Hub & Logs',
                              icon: Icons.file_upload_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'api_webhooks',
                              title: 'API & Webhooks',
                              subtitle: 'Access & Endpoints',
                              icon: Icons.link_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'audit_log',
                              title: 'System Audit Log',
                              subtitle: 'Activity & Audit Trail',
                              icon: Icons.article_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'sync_queue',
                              title: 'System Integration Sync',
                              subtitle: 'Live Sync Queue & Jobs',
                              icon: Icons.sync_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'preferences',
                              title: 'Preferences',
                              subtitle: 'Theme & Language',
                              icon: Icons.grid_view_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'subscription',
                              title: 'Subscription & Plan',
                              subtitle: 'Tier & Entitlements',
                              icon: Icons.subtitles_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'billing',
                              title: 'Billing',
                              subtitle: 'Invoices & Payment',
                              icon: Icons.receipt_long_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'account',
                              title: 'Account',
                              subtitle: 'Profile & Security',
                              icon: Icons.person_outline_rounded,
                            ),
                          ],
                          onChanged: (val) {
                            if (val == 'account') {
                              setState(() => _selectedIndex = 10);
                            } else {
                              setState(() {
                                _settingsSection = val;
                                if (val == 'system_settings') {
                                  _settingsTitle = 'Settings';
                                  _settingsSubtitle = '';
                                } else if (val == 'add_location') {
                                  _settingsTitle = 'Add Location';
                                  _settingsSubtitle =
                                      'Settings → Locations → Add Location';
                                } else if (val == 'locations') {
                                  _settingsTitle = 'Locations';
                                  _settingsSubtitle = 'Settings > Locations';
                                } else if (val == 'business_profile') {
                                  _settingsTitle = 'Business Profile';
                                  _settingsSubtitle =
                                      'Settings > Business Profile';
                                } else if (val == 'taxes_currency') {
                                  _settingsTitle = 'Taxes & Currency';
                                  _settingsSubtitle =
                                      'Manage your default currency, display formats, tax profiles, and calculation rules.';
                                } else if (val == 'documents_templates') {
                                  _settingsTitle = 'Document Settings';
                                  _settingsSubtitle =
                                      'Configure document formats, serial numbers, and brand elements for system-generated and external PDFs.';
                                } else if (val == 'team_directory') {
                                  _settingsTitle = 'Team & Access';
                                  _settingsSubtitle =
                                      'Manage your team, node allocations, and access permissions.';
                                } else if (val == 'roles_permissions') {
                                  _settingsTitle = 'Roles & Permissions';
                                  _settingsSubtitle =
                                      'Manage workspace roles, permissions and granular system capabilities.';
                                } else if (val == 'security_sso' ||
                                    val == 'security') {
                                  _settingsTitle = 'Settings > Security';
                                  _settingsSubtitle =
                                      'Enforce strong security policies, session handling and review active team session logs.';
                                } else if (val == 'sales_channels') {
                                  _settingsTitle = 'Settings > Sales Channels';
                                  _settingsSubtitle =
                                      'Connect, manage and configure active physical or digital checkout points of sale.';
                                } else if (val == 'integrations') {
                                  _settingsTitle = 'Settings > Integrations';
                                  _settingsSubtitle =
                                      'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                                } else if (val == 'notification_settings' ||
                                    val == 'notifications_schema') {
                                  _settingsTitle =
                                      'Settings > Notification Settings';
                                  _settingsSubtitle =
                                      'Choose which alerts you wish to receive across each system channel.';
                                } else if (val == 'barcode_printing' ||
                                    val == 'barcode') {
                                  _settingsTitle =
                                      'Settings > Barcode & Printing';
                                  _settingsSubtitle =
                                      'Configure barcode settings, manage printers and customize label templates.';
                                } else if (val == 'inventory_rules' ||
                                    val == 'rules') {
                                  _settingsTitle = 'Settings > Inventory Rules';
                                  _settingsSubtitle =
                                      'Define stock thresholds, reorder logic, and additional inventory rules for your business.';
                                } else if (val == 'purchasing_defaults' ||
                                    val == 'purchasing') {
                                  _settingsTitle =
                                      'Settings > Purchasing Defaults';
                                  _settingsSubtitle =
                                      'Configure buying, receiving and cost settings for your business.';
                                } else if (val == 'transfer_settings' ||
                                    val == 'transfer_defaults') {
                                  _settingsTitle =
                                      'Settings > Transfer Settings';
                                  _settingsSubtitle =
                                      'Configure stock transfer workflows, transit times and receiving preferences.';
                                } else if (val == 'import_export' ||
                                    val == 'import_export_studio' ||
                                    val == 'import_export_center') {
                                  _settingsTitle =
                                      'Settings > Import / Export Center';
                                  _settingsSubtitle =
                                      'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.';
                                } else if (val == 'api_webhooks' ||
                                    val == 'webhooks' ||
                                    val == 'api') {
                                  _settingsTitle = 'Settings > API & Webhooks';
                                  _settingsSubtitle =
                                      'Manage API access, configure webhooks, and integrate with external systems.';
                                } else if (val == 'audit_log' ||
                                    val == 'system_audit_log' ||
                                    val == 'activity_logs') {
                                  _settingsTitle =
                                      'Settings > System Audit Log';
                                  _settingsSubtitle =
                                      'Track all system changes, user actions, and important events across ThreadStock.';
                                } else if (val == 'sync_queue' ||
                                    val == 'system_integration_sync') {
                                  _settingsTitle =
                                      'Sync Queue > System Status > Sync';
                                  _settingsSubtitle =
                                      'Monitor real-time data flows between ThreadStock and connected external integrations.';
                                } else if (val == 'preferences') {
                                  _settingsTitle = 'Preferences';
                                  _settingsSubtitle =
                                      'Tailor the interface and default configurations for ThreadStock';
                                } else if (val == 'subscription') {
                                  _settingsTitle = 'Subscription & Plan';
                                  _settingsSubtitle =
                                      'Manage billing cycles, system limits, and package upgrades.';
                                } else if (val == 'billing') {
                                  _settingsTitle = 'Billing';
                                  _settingsSubtitle =
                                      'Manage payment instruments, corporate GSTIN, and past statements.';
                                }
                              });
                            }
                          },
                        )
                      else if (_selectedIndex == 10)
                        ThreadStockDropdown<String>(
                          value: 'account',
                          isBorderless: true,
                          menuWidth: 260,
                          triggerLabel: (_) => 'Settings → Account',
                          items: const [
                            ThreadStockDropdownItem(
                              value: 'account',
                              title: 'Settings → Account',
                              subtitle: 'Profile & Security',
                              icon: Icons.person_outline_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'preferences',
                              title: 'Settings → Preferences',
                              subtitle: 'Theme & Language',
                              icon: Icons.grid_view_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'subscription',
                              title: 'Settings → Plan',
                              subtitle: 'Subscription & Tier',
                              icon: Icons.subtitles_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'billing',
                              title: 'Settings → Billing',
                              subtitle: 'Invoices & Payment',
                              icon: Icons.receipt_long_outlined,
                            ),
                          ],
                          onChanged: (val) {
                            if (val == 'account') {
                              _safeSetState(() => _selectedIndex = 10);
                            } else {
                              _safeSetState(() => _selectedIndex = 9);
                            }
                          },
                        )
                      else if (!(_selectedIndex == 0) &&
                          !(_selectedIndex == 7) &&
                          !(_selectedIndex == 3 &&
                              (_purchasingTitle == 'Return to Supplier' ||
                                  _purchasingTitle == 'POs / Returns')) &&
                          !(_selectedIndex == 4 &&
                              (_transfersTitle == 'New Stock Transfer' ||
                                  _transfersTitle == 'TR-1042' ||
                                  _transfersTitle == 'Active' ||
                                  _transfersTitle == 'Transfer Order')) &&
                          !(_selectedIndex == 9 &&
                              (_settingsSection == 'roles_permissions' ||
                                  _settingsTitle == 'Roles & Permissions' ||
                                  _settingsSection == 'team_directory' ||
                                  _settingsTitle == 'Team & Access' ||
                                  _settingsTitle.contains(' > '))) &&
                          !(_selectedIndex == 2 &&
                              _salesTitle == 'Sales Analytics') &&
                          !(_selectedIndex == 1 &&
                              (_inventoryTitle == 'Product details' ||
                                  _inventoryTitle ==
                                      'Variant Matrix Configurator' ||
                                  _inventoryTitle == 'Create New Product' ||
                                  _inventoryTitle ==
                                      'Stock Count Reconciliation' ||
                                  _inventoryTitle == 'Active Stock Count' ||
                                  _inventoryTitle == 'Labels' ||
                                  _inventoryTitle == 'Location Details' ||
                                  _inventoryTitle == 'SoHo Flagship Store' ||
                                  _inventoryTitle == 'Locations' ||
                                  _inventoryTitle ==
                                      'Damaged Stock & Quarantine' ||
                                  _inventoryTitle == 'Damaged Stock' ||
                                  _inventoryTitle == 'Stock Ageing Report')) &&
                          !(_selectedIndex == 6 &&
                              (_insightsSubSection ==
                                      'restock_recommendation' ||
                                  _insightsSubSection == 'anomaly_center' ||
                                  _insightsSubSection == 'anomalies' ||
                                  _insightsSubSection == 'profitability' ||
                                  _insightsSubSection == 'locations' ||
                                  _insightsSubSection == 'suppliers' ||
                                  _insightsSubSection == 'forecast_accuracy' ||
                                  _insightsSubSection == 'dead_stock')))
                        _buildLocationDropdown(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Right: Search Bar + ThreadStock AI Button + Notification
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Search Bar with ⌘ K badge
                  Focus(
                    onFocusChange: (hasFocus) {
                      if (mounted) setState(() => _isSearchFocused = hasFocus);
                    },
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          (event.logicalKey == LogicalKeyboardKey.enter ||
                           event.logicalKey == LogicalKeyboardKey.space)) {
                        _openCommandPalette();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: InkWell(
                      key: const ValueKey('top_bar_search_action'),
                      onTap: _openCommandPalette,
                      canRequestFocus: false, // Single focus stop on parent Focus widget
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: context.screenWidth < 900
                            ? 160
                            : (context.isCompactDesktop ? 220 : 290),
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.85),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _isSearchFocused
                                ? AppShell.navFocusBorderColor
                                : const Color(0xFFDFD4C5),
                            width: _isSearchFocused ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: Color(0xFF8C8478),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                readOnly: true,
                                canRequestFocus: false, // Prevent duplicate focus stop inside search bar
                                controller:
                                    (_selectedIndex == 9 &&
                                        _settingsSection == 'settings_search')
                                    ? TextEditingController(text: 'tax')
                                    : null,
                                onTap: _openCommandPalette,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  hintText: _getSearchHint(),
                                  hintStyle: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    color: const Color(0xFF9E958A),
                                    fontWeight: FontWeight.w400,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            if (_selectedIndex == 9 &&
                                _settingsSection == 'settings_search')
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _settingsSection = 'system_settings';
                                    _settingsTitle = 'System Settings';
                                  });
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: Color(0xFF7A7267),
                                  ),
                                ),
                              )
                            else
                              ThreadStockTooltip.fromKey(
                                TooltipKey.searchShortcut,
                                child: InkWell(
                                  onTap: _openCommandPalette,
                                  canRequestFocus: false,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3ECE1),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFDCCFBD),
                                      ),
                                    ),
                                    child: Text(
                                      defaultTargetPlatform ==
                                              TargetPlatform.macOS
                                          ? '⌘ K'
                                          : 'Ctrl K',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF7A7267),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Dark Mode / Theme Toggle (Inactive - do not introduce dummy focus stop)
                  ThreadStockTooltip.fromKey(
                    TooltipKey.themeToggle,
                    child: Focus(
                      canRequestFocus: false,
                      child: InkWell(
                        onTap: () {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Dark mode is not yet enabled for this workspace.',
                              ),
                            ),
                          );
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFDFD4C5)),
                          ),
                          child: const Icon(
                            Icons.dark_mode_outlined,
                            size: 18,
                            color: Color(0xFF3A352F),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // ThreadStock AI Action Button
                  ThreadStockTooltip.fromKey(
                    TooltipKey.threadStockAi,
                    child: Focus(
                      onFocusChange: (hasFocus) {
                        if (mounted) setState(() => _isAiButtonFocused = hasFocus);
                      },
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.enter ||
                             event.logicalKey == LogicalKeyboardKey.space)) {
                          setState(() {
                            _selectedIndex = 7;
                            _aiStudioTitle = 'AI Studio';
                          });
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: InkWell(
                        key: const ValueKey('top_bar_ai_action'),
                        onTap: () {
                          setState(() {
                            _selectedIndex = 7;
                            _aiStudioTitle = 'AI Studio';
                          });
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 38,
                          padding: EdgeInsets.symmetric(
                            horizontal: context.isCompactDesktop ? 10 : 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7EFE4).withOpacity(0.9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _isAiButtonFocused
                                  ? AppShell.navFocusBorderColor
                                  : const Color(0xFFDECDB9),
                              width: _isAiButtonFocused ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.auto_awesome_outlined,
                                size: 16,
                                color: Color(0xFFBA8A55),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                context.isCompactDesktop
                                    ? 'AI'
                                    : (_selectedIndex == 7 &&
                                              (_aiStudioSubSection ==
                                                      'demand_forecast' ||
                                                  _aiStudioTitle ==
                                                      'Demand Forecast' ||
                                                  _aiStudioSubSection ==
                                                      'ai_history' ||
                                                  _aiStudioTitle == 'AI History' ||
                                                  _aiStudioSubSection ==
                                                      'ai_actions' ||
                                                  _aiStudioSubSection ==
                                                      'proposal_detail' ||
                                                  _aiStudioTitle ==
                                                      'Proposal Detail' ||
                                                  _aiStudioTitle == 'AI Actions' ||
                                                  _aiStudioTitle == 'AI Studio')
                                          ? 'AI Studio Active'
                                          : (_selectedIndex == 6 &&
                                                    (_insightsSubSection ==
                                                            'profitability' ||
                                                        _insightsSubSection ==
                                                            'locations' ||
                                                        _insightsSubSection ==
                                                            'suppliers' ||
                                                        _insightsSubSection ==
                                                            'forecast_accuracy')
                                                ? 'AI Agent'
                                                : 'ThreadStock AI')),
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      (_selectedIndex == 6 &&
                                          (_insightsSubSection == 'profitability' ||
                                              _insightsSubSection == 'locations' ||
                                              _insightsSubSection == 'suppliers' ||
                                              _insightsSubSection ==
                                                  'forecast_accuracy'))
                                      ? const Color(0xFF1E1C1A)
                                      : const Color(0xFF946A36),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Bell Notification Icon with Toggle & Unread Dot
                  ThreadStockTooltip.fromKey(
                    TooltipKey.notifications,
                    child: Focus(
                      onFocusChange: (hasFocus) {
                        if (mounted) setState(() => _isNotificationsFocused = hasFocus);
                      },
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.enter ||
                             event.logicalKey == LogicalKeyboardKey.space)) {
                          setState(() {
                            _isActivityDrawerOpen = !_isActivityDrawerOpen;
                          });
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: InkWell(
                        key: const ValueKey('top_bar_notifications_action'),
                        onTap: () {
                          setState(() {
                            _isActivityDrawerOpen = !_isActivityDrawerOpen;
                          });
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: _isActivityDrawerOpen
                                ? const Color(0xFFF3ECE2)
                                : Colors.white.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _isNotificationsFocused
                                  ? AppShell.navFocusBorderColor
                                  : (_isActivityDrawerOpen
                                      ? const Color(0xFFBA8A55)
                                      : const Color(0xFFDFD4C5)),
                              width: _isNotificationsFocused ? 1.5 : 1.0,
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const Icon(
                                Icons.notifications_none_rounded,
                                size: 18,
                                color: Color(0xFF3A352F),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  width: 6.5,
                                  height: 6.5,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFBA8A55),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!(_selectedIndex == 2 &&
                          _salesTitle == 'Sales Analytics') &&
                      !(_selectedIndex == 1 &&
                          _inventoryTitle == 'Inventory Analytics')) ...[
                    const SizedBox(width: 10),

                    // User Profile Avatar & Switch Business Popup
                    PopupMenuButton<String>(
                      tooltip:
                          '${_resolvedUserName ?? "User"} • ${_resolvedWorkspaceName ?? "Workspace"}',
                      offset: const Offset(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(
                          color: Color(0xFFEADBCA),
                          width: 1,
                        ),
                      ),
                      color: Colors.white,
                      elevation: 8,
                      onSelected: (val) async {
                        if (val == 'switch_business') {
                          SwitchBusinessDialog.show(
                            context,
                            onBusinessSelected: _handleBusinessSwitch,
                          );
                        } else if (val == 'profile') {
                          setState(() => _selectedIndex = 10);
                        } else if (val == 'shortcuts') {
                          KeyboardShortcutsDialog.show(context);
                        } else if (val == 'sign_out') {
                          debugPrint('[Logout] tapped');
                          debugPrint('[Logout] calling Supabase signOut');
                          await AuthService.instance.signOut();
                          debugPrint('[Logout] Supabase signOut returned');
                        }
                      },
                      itemBuilder: (context) => [
                        if (_accessibleBusinessesState ==
                                AccessibleBusinessesState.failure ||
                            (_accessibleBusinessesState ==
                                    AccessibleBusinessesState.success &&
                                _accessibleBusinessCount > 1)) ...[
                          PopupMenuItem<String>(
                            value: 'switch_business',
                            height: 38,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.apartment_rounded,
                                  size: 17,
                                  color: _accessibleBusinessesState ==
                                          AccessibleBusinessesState.failure
                                      ? const Color(0xFFC04438)
                                      : const Color(0xFF8D6433),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _accessibleBusinessesState ==
                                          AccessibleBusinessesState.failure
                                      ? 'Switch Business (Retry)'
                                      : 'Switch Business',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(height: 1),
                        ],
                        PopupMenuItem<String>(
                          value: 'profile',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.person_outline_rounded,
                                size: 17,
                                color: Color(0xFF5E574E),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'My Profile',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(height: 1),
                        PopupMenuItem<String>(
                          value: 'shortcuts',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.keyboard_outlined,
                                size: 17,
                                color: Color(0xFF5E574E),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Keyboard Shortcuts',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(height: 1),
                        PopupMenuItem<String>(
                          value: 'sign_out',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.logout_rounded,
                                size: 17,
                                color: Color(0xFF9E4738),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Sign Out',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF9E4738),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(19),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xFF8D7B38),
                            borderRadius: BorderRadius.circular(19),
                            border: Border.all(
                              color: const Color(0xFFDFD4C5),
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _resolvedUserInitials ?? 'TS',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getPageTitle() {
    switch (_selectedIndex) {
      case 0:
        return _overviewTitle;
      case 1:
        return _inventoryTitle;
      case 2:
        return _salesTitle;
      case 3:
        return _purchasingTitle;
      case 4:
        return 'Transfers';
      case 5:
        return 'Suppliers';
      case 6:
        return _insightsTitle;
      case 7:
        return _aiStudioTitle;
      case 8:
        return _automationsTitle;
      case 9:
        return 'Settings';
      case 10:
        return 'My Profile';
      case 11:
        return 'Catalog Manager';
      case 12:
        return 'Collections';
      case 13:
        return 'Brands';
      case 14:
        return 'Attributes';
      case 15:
        return 'Customers';
      case 16:
        return _settingsTitle.isNotEmpty && _settingsTitle != 'Settings'
            ? _settingsTitle
            : 'Team & Access';
      default:
        return 'Operational Overview';
    }
  }

  Widget _buildSettingsBreadcrumbTitle() {
    final parts = _settingsTitle.split(' > ');
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (int i = 0; i < parts.length; i++) ...[
          if (i > 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '›',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF9E958A),
                ),
              ),
            ),
          ],
          InkWell(
            onTap: () {
              if (i == 0) {
                if (parts[0] == 'Integrations') {
                  setState(() {
                    _settingsSection = 'integrations';
                    _settingsTitle = 'Settings > Integrations';
                    _settingsSubtitle =
                        'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                  });
                } else {
                  setState(() {
                    _settingsSection = 'system_settings';
                    _settingsTitle = 'Settings';
                    _settingsSubtitle = '';
                  });
                }
              } else if (i == 1 && parts[1] == 'System Status') {
                setState(() {
                  _settingsSection = 'system_settings';
                  _settingsTitle = 'Settings';
                  _settingsSubtitle = '';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Roles' || parts[1] == 'Roles & Permissions')) {
                setState(() {
                  _settingsSection = 'roles_permissions';
                  _settingsTitle = 'Roles & Permissions';
                  _settingsSubtitle =
                      'Manage workspace roles, permissions and granular system capabilities.';
                });
              } else if (i == 1 && parts[1] == 'Sales Channels') {
                setState(() {
                  _settingsSection = 'sales_channels';
                  _settingsTitle = 'Settings > Sales Channels';
                  _settingsSubtitle =
                      'Connect, manage and configure active physical or digital checkout points of sale.';
                });
              } else if (i == 1 && parts[1] == 'Integrations') {
                setState(() {
                  _settingsSection = 'integrations';
                  _settingsTitle = 'Settings > Integrations';
                  _settingsSubtitle =
                      'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Notification Settings' ||
                      parts[1] == 'Notifications Schema' ||
                      parts[1] == 'Notification Preferences')) {
                setState(() {
                  _settingsSection = 'notification_settings';
                  _settingsTitle = 'Settings > Notification Settings';
                  _settingsSubtitle =
                      'Choose which alerts you wish to receive across each system channel.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Barcode & Printing' || parts[1] == 'Barcode')) {
                setState(() {
                  _settingsSection = 'barcode_printing';
                  _settingsTitle = 'Settings > Barcode & Printing';
                  _settingsSubtitle =
                      'Configure barcode settings, manage printers and customize label templates.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Inventory Rules' || parts[1] == 'Rules')) {
                setState(() {
                  _settingsSection = 'inventory_rules';
                  _settingsTitle = 'Settings > Inventory Rules';
                  _settingsSubtitle =
                      'Define stock thresholds, reorder logic, and additional inventory rules for your business.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Purchasing Defaults' ||
                      parts[1] == 'Purchasing')) {
                setState(() {
                  _settingsSection = 'purchasing_defaults';
                  _settingsTitle = 'Settings > Purchasing Defaults';
                  _settingsSubtitle =
                      'Configure buying, receiving and cost settings for your business.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Transfer Settings' ||
                      parts[1] == 'Transfers')) {
                setState(() {
                  _settingsSection = 'transfer_settings';
                  _settingsTitle = 'Settings > Transfer Settings';
                  _settingsSubtitle =
                      'Configure stock transfer workflows, transit times and receiving preferences.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Import / Export Center' ||
                      parts[1] == 'Import / Export' ||
                      parts[1] == 'Import/Export Studio')) {
                setState(() {
                  _settingsSection = 'import_export';
                  _settingsTitle = 'Settings > Import / Export Center';
                  _settingsSubtitle =
                      'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'API & Webhooks' ||
                      parts[1] == 'Webhooks' ||
                      parts[1] == 'API')) {
                setState(() {
                  _settingsSection = 'api_webhooks';
                  _settingsTitle = 'Settings > API & Webhooks';
                  _settingsSubtitle =
                      'Manage API access, configure webhooks, and integrate with external systems.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'System Audit Log' ||
                      parts[1] == 'Audit Log' ||
                      parts[1] == 'Activity Logs')) {
                setState(() {
                  _settingsSection = 'audit_log';
                  _settingsTitle = 'Settings > System Audit Log';
                  _settingsSubtitle =
                      'Track all system changes, user actions, and important events across ThreadStock.';
                });
              }
            },
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    parts[i],
                    style: i == parts.length - 1
                        ? GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF181614),
                          )
                        : GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF7E766B),
                          ),
                  ),
                  if (i == parts.length - 1 &&
                      (parts[i] == 'Notification Settings' ||
                          parts[i] == 'Notifications Schema' ||
                          parts[i] == 'Notification Preferences' ||
                          parts[i] == 'Barcode & Printing' ||
                          parts[i] == 'Barcode' ||
                          parts[i] == 'Inventory Rules' ||
                          parts[i] == 'Rules' ||
                          parts[i].contains('Warehouse') ||
                          parts[i].contains('Purchasing Defaults') ||
                          parts[i].contains('Transfer Settings') ||
                          parts[i].contains('Import / Export') ||
                          parts[i].contains('API & Webhooks') ||
                          parts[i].contains('Audit Log') ||
                          parts[i].contains('Sync'))) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: Color(0xFF181614),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
