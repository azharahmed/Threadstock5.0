import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../business/current_business_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Authoritative status of a permission evaluation.
enum PermissionAuthorizationStatus {
  loading,
  authorized,
  unauthorized,
  error,
}

/// Application Authorization Context for UX and Navigation.
///
/// NOTE: The Flutter authorization layer is for UX and navigation convenience only.
/// It is NOT a security boundary. Database RLS policies and server-authoritative
/// RPCs enforce actual security boundaries.
class AuthorizationService extends ChangeNotifier {
  AuthorizationService({this.client});

  final SupabaseClient? client;

  static final AuthorizationService instance = AuthorizationService();

  SupabaseClient? _overrideClient;

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    if (_overrideClient != null) return _overrideClient;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void setClientForTesting(SupabaseClient? client) {
    _overrideClient = client;
  }

  bool _isOwner = false;
  String? _roleName;
  String? _roleId;
  String? _teamMemberId;
  String? _membershipStatus;
  String? _locationScope;
  final Set<String> _assignedLocationIds = <String>{};
  final Set<String> _permissions = <String>{};
  bool _isLoading = false;
  Object? _lastError;
  int _refreshGeneration = 0;

  bool get isOwner => _isOwner;
  String? get roleName => _roleName;
  String? get roleId => _roleId;
  String? get teamMemberId => _teamMemberId;
  String? get membershipStatus => _membershipStatus;
  String? get locationScope => _locationScope;
  Set<String> get assignedLocationIds => Set.unmodifiable(_assignedLocationIds);
  Set<String> get permissions => Set.unmodifiable(_permissions);
  bool get isLoading => _isLoading;
  Object? get lastError => _lastError;
  bool get hasLoadError => _lastError != null;
  String? get lastRefreshedUserId => _lastRefreshedUserId;
  String? get lastRefreshedBusinessId => _lastRefreshedBusinessId;
  DateTime? get lastRefreshedTime => _lastRefreshedTime;
  int get refreshGeneration => _refreshGeneration;

  /// Full standard catalog of permission codes defined in Migration 020 / 021.
  static const Set<String> allCatalogPermissions = {
    'customers.manage',
    'customers.view',
    'insights.export',
    'insights.view',
    'inventory.adjust',
    'inventory.import',
    'inventory.manage',
    'inventory.view',
    'purchasing.manage',
    'purchasing.receive',
    'purchasing.view',
    'sales.create',
    'sales.hold',
    'sales.refund',
    'sales.view',
    'settings.manage',
    'settings.view',
    'team.manage',
    'team.view',
    'transfers.manage',
    'transfers.view',
  };

  /// Legacy permission aliases mapped to authoritative database catalog codes.
  static const Map<String, String> _legacyPermissionAliases = {
    'purchasing.create': 'purchasing.manage',
    'transfers.create': 'transfers.manage',
    'transfers.receive': 'transfers.manage',
    'sales.discount': 'sales.create',
  };

  bool _testExplicitlyConfigured = false;

  /// Checks if current user has permission for the specified code.
  /// Owners have full catalog permissions for the verified current business.
  bool can(String permissionCode) {
    final effectiveCode =
        _legacyPermissionAliases[permissionCode] ?? permissionCode;
    if (!allCatalogPermissions.contains(effectiveCode)) {
      return false;
    }

    // In isolated tests (never in release mode), honor explicit test overrides
    if (_testExplicitlyConfigured && !kReleaseMode) {
      return _permissions.contains(effectiveCode);
    }

    final sb = _resolvedClient;
    if (sb == null) {
      // Fail closed: Client unavailable must never grant permissions in production
      return false;
    }

    final user = sb.auth.currentUser;
    if (user == null) {
      // Fail closed: Unauthenticated user has no permissions
      return false;
    }

    final currentBizId = CurrentBusinessService.instance.currentBusinessId;
    if (currentBizId == null || currentBizId.isEmpty) {
      return false;
    }

    // Fail closed if loading, errored, or not loaded
    if (_isLoading || _lastError != null || !isLoaded) {
      return false;
    }

    // Fail closed if cached authorization does not match the active user or active business
    if (_lastRefreshedUserId == null || _lastRefreshedUserId != user.id) {
      return false;
    }
    if (_lastRefreshedBusinessId == null ||
        _lastRefreshedBusinessId != currentBizId) {
      return false;
    }

    // Suspended or inactive members have no access
    if (_membershipStatus != null && _membershipStatus != 'active') {
      return false;
    }

    // Verified Owner status for current business and user
    if (_isOwner) {
      return true;
    }

    return _permissions.contains(effectiveCode);
  }

  /// Checks if caller has authoritative access to a target location in the given business.
  /// Strictly follows Migration 057 / 070 (check_caller_location_access & require_location_access):
  /// - Fail closed: null or empty locationId or businessId returns false.
  /// - Missing, loading, failed, or unverified evidence fails closed.
  /// - Mismatched actor or business strictly fails closed.
  /// - Owner: has access to all active locations of their verified business.
  /// - Role with locationScope == 'all': has access to all locations of their business.
  /// - Role with locationScope == 'selected': requires explicit assignment in assignedLocationIds.
  /// - Unknown or unassigned: fails closed.
  bool hasLocationAccess(String? locationId, {String? businessId}) {
    if (locationId == null || locationId.trim().isEmpty) {
      return false;
    }
    final targetBizId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (targetBizId == null || targetBizId.trim().isEmpty) {
      return false;
    }

    if (!hasVerifiedLocationScope(targetBizId)) return false;

    // Suspended or inactive members have no access
    if (_membershipStatus != null && _membershipStatus != 'active') {
      return false;
    }

    // Verified owner has access to all active locations of their business
    if (_isOwner) {
      return true;
    }

    if (_locationScope == 'all') {
      return true;
    }

    if (_locationScope == 'selected') {
      return _assignedLocationIds.contains(locationId.trim().toLowerCase());
    }

    // Unknown, null, or unassigned location scope: strictly fail closed
    return false;
  }

  /// Distinguishes a verified empty scope from pending or failed authorization.
  bool hasVerifiedLocationScope(String businessId) {
    if (_testExplicitlyConfigured && !kReleaseMode) return true;
    final user = _resolvedClient?.auth.currentUser;
    return user != null &&
        !_isLoading &&
        _lastError == null &&
        isLoaded &&
        _lastRefreshedUserId == user.id &&
        _lastRefreshedBusinessId == businessId;
  }

  /// Evaluates permission state distinguishing loading, authorized, unauthorized, and error.
  PermissionAuthorizationStatus evaluateStatus(String permissionCode) {
    if (_lastError != null) return PermissionAuthorizationStatus.error;
    if (_isLoading && !isLoaded) return PermissionAuthorizationStatus.loading;
    return can(permissionCode)
        ? PermissionAuthorizationStatus.authorized
        : PermissionAuthorizationStatus.unauthorized;
  }

  /// Checks if current user has any of the specified permissions.
  bool canAny(Iterable<String> permissionCodes) {
    return permissionCodes.any(can);
  }

  /// Checks if current user has all of the specified permissions.
  bool canAll(Iterable<String> permissionCodes) {
    return permissionCodes.every(can);
  }

  /// Returns true if authorization state has finished loading and is bound to identity.
  bool get isLoaded =>
      !_isLoading &&
      ((_lastRefreshedTime != null &&
              _lastRefreshedUserId != null &&
              _lastRefreshedBusinessId != null) ||
          _testExplicitlyConfigured);

  String? _inFlightKey;
  Future<void>? _inFlightRefresh;
  int? _inFlightGeneration;
  String? _lastRefreshedBusinessId;
  String? _lastRefreshedUserId;
  DateTime? _lastRefreshedTime;

  @visibleForTesting
  int? get inFlightGeneration => _inFlightGeneration;

  @visibleForTesting
  String? get inFlightKey => _inFlightKey;

  /// Synchronous reset method for logout or switching context.
  void reset() => clear();

  /// Clears in-memory authorization state on logout or tenant switch.
  void clear() {
    final hadData =
        _permissions.isNotEmpty ||
        _isOwner ||
        _roleName != null ||
        _roleId != null ||
        _isLoading ||
        _locationScope != null ||
        _assignedLocationIds.isNotEmpty ||
        _lastRefreshedUserId != null ||
        _lastRefreshedBusinessId != null;
    _refreshGeneration++;
    _testExplicitlyConfigured = false;
    _isOwner = false;
    _roleName = null;
    _roleId = null;
    _teamMemberId = null;
    _membershipStatus = null;
    _locationScope = null;
    _assignedLocationIds.clear();
    _permissions.clear();
    _isLoading = false;
    _lastError = null;
    _inFlightKey = null;
    _inFlightRefresh = null;
    _inFlightGeneration = null;
    _lastRefreshedBusinessId = null;
    _lastRefreshedUserId = null;
    _lastRefreshedTime = null;
    _overrideClient = null;
    if (hadData) {
      notifyListeners();
    }
  }

  @visibleForTesting
  static Future<void> Function({String? businessId})?
      refreshAuthorizationOverride;

  /// Loads real role and permission context from Supabase for the current business.
  Future<void> refreshAuthorization({
    String? businessId,
    SupabaseClient? overrideClient,
    bool forceRefresh = false,
  }) async {
    if (refreshAuthorizationOverride != null) {
      await refreshAuthorizationOverride!(businessId: businessId);
      return;
    }

    // If running in test mode with explicitly configured permissions and no client, preserve test configuration
    if (_testExplicitlyConfigured &&
        overrideClient == null &&
        _resolvedClient == null) {
      return;
    }
    _testExplicitlyConfigured = false;
    if (overrideClient != null) {
      _overrideClient = overrideClient;
    }
    final sb = overrideClient ?? _resolvedClient;
    if (sb == null) {
      clear();
      return;
    }

    final user = sb.auth.currentUser;
    final targetBizId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;

    if (user == null ||
        targetBizId == null ||
        targetBizId.isEmpty ||
        !CurrentBusinessService.isValidUuid(targetBizId)) {
      clear();
      return;
    }

    final refreshKey = '$targetBizId:${user.id}';

    // Deduplication check: if refresh for the same user and business is already in flight, await it
    if (_inFlightKey == refreshKey && _inFlightRefresh != null) {
      AppLogger.debug('AuthorizationService', 'Awaiting already in-flight authorization refresh for $refreshKey');
      await _inFlightRefresh;
      return;
    }

    // Idempotency check: if refreshed within last 3 seconds for same user and business, reuse
    if (!forceRefresh &&
        _lastRefreshedBusinessId == targetBizId &&
        _lastRefreshedUserId == user.id &&
        _lastRefreshedTime != null &&
        DateTime.now().difference(_lastRefreshedTime!) <
            const Duration(seconds: 3)) {
      AppLogger.debug('AuthorizationService', 'Reusing fresh authorization for $refreshKey (idempotent no-op)');
      return;
    }

    final int currentGen = ++_refreshGeneration;
    _inFlightKey = refreshKey;
    _inFlightGeneration = currentGen;
    final completer = Completer<void>();
    _inFlightRefresh = completer.future;

    // Invalidate previous authorization fields immediately before loading to ensure isolation
    _isOwner = false;
    _roleName = null;
    _roleId = null;
    _teamMemberId = null;
    _membershipStatus = null;
    _locationScope = null;
    _assignedLocationIds.clear();
    _permissions.clear();
    _lastRefreshedBusinessId = null;
    _lastRefreshedUserId = null;
    _lastRefreshedTime = null;
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    bool localIsOwner = false;
    String? localRoleName;
    String? localRoleId;
    String? localTeamMemberId;
    String? localMembershipStatus;
    String? localLocationScope;
    final Set<String> localAssignedLocationIds = <String>{};
    final Set<String> localPermissions = <String>{};
    Object? localError;

    try {
      // 1. Authoritative check from current business context if already in memory
      final activeBiz = CurrentBusinessService.instance.currentBusiness;
      if (activeBiz != null &&
          activeBiz.id == targetBizId &&
          activeBiz.ownerUserId.isNotEmpty &&
          activeBiz.ownerUserId == user.id) {
        localIsOwner = true;
        localRoleName = 'Owner';
        localLocationScope = 'all';
        localMembershipStatus = 'active';
        localPermissions.addAll(allCatalogPermissions);
      } else {
        // 2. Check if user is business owner in database
        final bizRow = await sb
            .from('businesses')
            .select('id, owner_user_id')
            .eq('id', targetBizId)
            .maybeSingle();

        if (bizRow != null && bizRow['owner_user_id'] == user.id) {
          localIsOwner = true;
          localRoleName = 'Owner';
          localLocationScope = 'all';
          localMembershipStatus = 'active';
          localPermissions.addAll(allCatalogPermissions);
        } else {
          // 3. Fetch membership status (Migration 057 requires active membership)
          final memberRow = await sb
              .from('memberships')
              .select('status')
              .eq('business_id', targetBizId)
              .eq('user_id', user.id)
              .maybeSingle();

          if (memberRow != null) {
            localMembershipStatus = memberRow['status'] as String?;
          }

          // Explicitly suspended or inactive members have no permissions or location access
          if (localMembershipStatus == 'active') {
            // 4. Fetch team_member entry with role and permissions
            final tmRow = await sb
                .from('team_members')
                .select(
                  'id, role_id, status, roles(id, name, is_system, location_scope)',
                )
                .eq('business_id', targetBizId)
                .eq('user_id', user.id)
                .maybeSingle();

            if (tmRow != null && tmRow['status'] == 'active') {
              localTeamMemberId = tmRow['id'] as String?;
              localRoleId = tmRow['role_id'] as String?;
              final rolesData = tmRow['roles'];

              if (rolesData is Map) {
                localRoleName = rolesData['name'] as String?;
                // Migration 057 line 86: coalesce(r.location_scope, 'all')
                final rawScope = rolesData['location_scope'] as String?;
                localLocationScope = rawScope ?? 'all';

                if (localRoleName == 'Owner') {
                  localIsOwner = true;
                  localLocationScope = 'all';
                  localMembershipStatus = 'active';
                  localPermissions.addAll(allCatalogPermissions);
                }
              }

              if (!localIsOwner && localRoleId != null) {
                // 5. Fetch permissions assigned to this role
                final rpRows = await sb
                    .from('role_permissions')
                    .select('permissions(code)')
                    .eq('role_id', localRoleId)
                    .limit(200);

                for (final row in rpRows) {
                  final pData = row['permissions'];
                  if (pData is Map) {
                    final code = pData['code'] as String?;
                    if (code != null) {
                      localPermissions.add(code);
                    }
                  }
                }

                // 6. If location_scope is 'selected', fetch role_locations
                if (localLocationScope == 'selected') {
                  final rlRows = await sb
                      .from('role_locations')
                      .select('location_id')
                      .eq('role_id', localRoleId)
                      .limit(500);

                  for (final row in rlRows) {
                    final locId = row['location_id']?.toString();
                    if (locId != null && locId.isNotEmpty) {
                      localAssignedLocationIds.add(locId.trim().toLowerCase());
                    }
                  }
                }
              }
            }
          }
        }
      }
    } catch (e) {
      localError = e;
      AppLogger.warn('AuthorizationService', 'Error loading authorization: $e');
    } finally {
      // Guard against stale asynchronous completion across logout, clear(), actor change, tenant change, or newer refresh
      final isStale = currentGen != _refreshGeneration ||
          _inFlightGeneration != currentGen ||
          sb.auth.currentUser?.id != user.id;

      // Only clean up in-flight tracking fields if they belong to this exact refresh generation.
      // A stale completion must NEVER clear another refresh's tracking fields or interfere with deduplication.
      if (_inFlightGeneration == currentGen) {
        _inFlightKey = null;
        _inFlightRefresh = null;
        _inFlightGeneration = null;
      }
      if (!completer.isCompleted) completer.complete();

      if (isStale) {
        AppLogger.debug('AuthorizationService', 'Suppressed stale authorization refresh for $refreshKey (gen $currentGen != $_refreshGeneration)');
      } else {
        _isLoading = false;
        _lastError = localError;

        if (localError == null) {
          // Atomically publish complete local results
          _isOwner = localIsOwner;
          _roleName = localRoleName;
          _roleId = localRoleId;
          _teamMemberId = localTeamMemberId;
          _membershipStatus = localMembershipStatus;
          _locationScope = localLocationScope;
          _assignedLocationIds.clear();
          _assignedLocationIds.addAll(localAssignedLocationIds);
          _permissions.clear();
          _permissions.addAll(localPermissions);
          _lastRefreshedBusinessId = targetBizId;
          _lastRefreshedUserId = user.id;
          _lastRefreshedTime = DateTime.now();
        } else {
          // On error, clear all fields so no partial or prior grants are preserved
          _isOwner = false;
          _roleName = null;
          _roleId = null;
          _teamMemberId = null;
          _membershipStatus = null;
          _locationScope = null;
          _assignedLocationIds.clear();
          _permissions.clear();
          _lastRefreshedBusinessId = null;
          _lastRefreshedUserId = null;
          _lastRefreshedTime = null;
        }

        AppLogger.warn('AuthorizationService', 'Authorization refreshed: '
          'businessId=$targetBizId, userId=${user.id}, isOwner=$_isOwner, role=$_roleName, scope=$_locationScope, assignedLocations=${_assignedLocationIds.length}, permissionCount=${_permissions.length}, error=$_lastError');
        notifyListeners();
      }
    }
  }

  @visibleForTesting
  void setPermissionsForTesting({
    bool isOwner = false,
    String? roleName,
    Set<String>? permissions,
    String? locationScope,
    Set<String>? assignedLocationIds,
    String? userId,
    String? businessId,
  }) {
    assert(!kReleaseMode, 'Cannot configure test permissions in release mode');
    if (kReleaseMode) return;
    _refreshGeneration++;
    _testExplicitlyConfigured = true;
    _isOwner = isOwner;
    _roleName = roleName ?? (isOwner ? 'Owner' : 'Staff');
    _locationScope = locationScope ?? (isOwner ? 'all' : null);
    _assignedLocationIds.clear();
    if (assignedLocationIds != null) {
      _assignedLocationIds.addAll(
        assignedLocationIds.map((l) => l.trim().toLowerCase()),
      );
    }
    _permissions.clear();
    if (isOwner) {
      _permissions.addAll(allCatalogPermissions);
    } else if (permissions != null) {
      _permissions.addAll(permissions);
    }
    _lastRefreshedUserId = userId ?? _resolvedClient?.auth.currentUser?.id;
    _lastRefreshedBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    _lastRefreshedTime = DateTime.now();
    _lastError = null;
    _isLoading = false;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _refreshGeneration++;
    _testExplicitlyConfigured = false;
    _isOwner = false;
    _roleName = null;
    _roleId = null;
    _teamMemberId = null;
    _membershipStatus = null;
    _locationScope = null;
    _assignedLocationIds.clear();
    _permissions.clear();
    _lastRefreshedBusinessId = null;
    _lastRefreshedUserId = null;
    _lastRefreshedTime = null;
    _isLoading = false;
    _lastError = null;
    _inFlightKey = null;
    _inFlightRefresh = null;
    _inFlightGeneration = null;
    notifyListeners();
  }

  @visibleForTesting
  void setLoadErrorForTesting(Object? error) {
    _testExplicitlyConfigured = false;
    _lastError = error;
    _isLoading = false;
    _lastRefreshedTime = null;
    notifyListeners();
  }

  @visibleForTesting
  void setLoadingForTesting(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }
}
