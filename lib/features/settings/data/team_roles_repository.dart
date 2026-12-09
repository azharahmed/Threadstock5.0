import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/network/unconfirmed_write.dart';

/// Representation of a permission record in the database catalog.
class AppPermission {
  final String code;
  final String name;
  final String module;
  final String description;

  const AppPermission({
    required this.code,
    required this.name,
    required this.module,
    this.description = '',
  });

  static const List<AppPermission> catalog = [
    // Inventory (4)
    AppPermission(
      code: 'inventory.view',
      name: 'View Inventory',
      module: 'Inventory',
      description: 'View products, stock levels, variants and stock history',
    ),
    AppPermission(
      code: 'inventory.manage',
      name: 'Manage Products & Catalog',
      module: 'Inventory',
      description:
          'Create, update and manage products, categories and variants',
    ),
    AppPermission(
      code: 'inventory.adjust',
      name: 'Adjust Stock & Reconciliation',
      module: 'Inventory',
      description:
          'Perform manual inventory adjustments, shrinkage & stock counts',
    ),
    AppPermission(
      code: 'inventory.import',
      name: 'Import Inventory Data',
      module: 'Inventory',
      description: 'Bulk import products and barcode configurations via CSV',
    ),

    // Sales (4)
    AppPermission(
      code: 'sales.view',
      name: 'View Sales & Orders',
      module: 'Sales & Checkout',
      description: 'View transaction history, tickets and sales registers',
    ),
    AppPermission(
      code: 'sales.create',
      name: 'Create Sales & POS Checkout',
      module: 'Sales & Checkout',
      description:
          'Ring up orders, apply tenders, and complete POS transactions',
    ),
    AppPermission(
      code: 'sales.hold',
      name: 'Hold & Resume Sales',
      module: 'Sales & Checkout',
      description: 'Park active carts and recall held tickets',
    ),
    AppPermission(
      code: 'sales.refund',
      name: 'Process Refunds & Returns',
      module: 'Sales & Checkout',
      description: 'Process customer returns and issue credit/refund tenders',
    ),

    // Purchasing (3)
    AppPermission(
      code: 'purchasing.view',
      name: 'View Purchasing & POs',
      module: 'Purchasing',
      description: 'View purchase orders and incoming delivery tracking',
    ),
    AppPermission(
      code: 'purchasing.manage',
      name: 'Manage Purchasing & Suppliers',
      module: 'Purchasing',
      description: 'Create purchase orders, manage vendor contacts and prices',
    ),
    AppPermission(
      code: 'purchasing.receive',
      name: 'Receive PO Shipments',
      module: 'Purchasing',
      description:
          'Check in goods arrivals and reconcile PO shipment discrepancies',
    ),

    // Transfers (2)
    AppPermission(
      code: 'transfers.view',
      name: 'View Transfers',
      module: 'Transfers',
      description: 'View inter-location transit shipments and requests',
    ),
    AppPermission(
      code: 'transfers.manage',
      name: 'Manage Stock Transfers',
      module: 'Transfers',
      description: 'Initiate, approve and dispatch inventory transfers',
    ),

    // Customers (2)
    AppPermission(
      code: 'customers.view',
      name: 'View Customers',
      module: 'Customers',
      description: 'View customer directory and purchase histories',
    ),
    AppPermission(
      code: 'customers.manage',
      name: 'Manage Customer Accounts',
      module: 'Customers',
      description: 'Create, edit and manage customer contact profiles',
    ),

    // Team (2)
    AppPermission(
      code: 'team.view',
      name: 'View Team Members',
      module: 'Team & Access',
      description: 'View staff directory, active accounts and assigned roles',
    ),
    AppPermission(
      code: 'team.manage',
      name: 'Manage Team & Invitations',
      module: 'Team & Access',
      description:
          'Invite members, update store assignments and deactivate accounts',
    ),

    // Insights (2)
    AppPermission(
      code: 'insights.view',
      name: 'View Analytics & Reports',
      module: 'Analytics & Insights',
      description:
          'Access sales trajectories, KPI dashboards and inventory reports',
    ),
    AppPermission(
      code: 'insights.export',
      name: 'Export Business Intelligence',
      module: 'Analytics & Insights',
      description:
          'Export raw analytical tables and management financial summaries',
    ),

    // Settings (2)
    AppPermission(
      code: 'settings.view',
      name: 'View Store Settings',
      module: 'Settings & Config',
      description: 'View store profiles, tax setup and system preferences',
    ),
    AppPermission(
      code: 'settings.manage',
      name: 'Manage Store Configuration',
      module: 'Settings & Config',
      description: 'Configure roles, tax profiles, printers and integrations',
    ),
  ];
}

/// Representation of an access role backed by the database.
class AppRole {
  final String id;
  final String businessId;
  final String name;
  final String description;
  final bool isSystem;
  final String locationScope; // 'all' or 'selected'
  final Set<String> permissionCodes;
  final List<String> locationIds;
  final int memberCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const AppRole({
    required this.id,
    required this.businessId,
    required this.name,
    required this.description,
    this.isSystem = false,
    this.locationScope = 'all',
    this.permissionCodes = const {},
    this.locationIds = const [],
    this.memberCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  AppRole copyWith({
    String? id,
    String? businessId,
    String? name,
    String? description,
    bool? isSystem,
    String? locationScope,
    Set<String>? permissionCodes,
    List<String>? locationIds,
    int? memberCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AppRole(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      name: name ?? this.name,
      description: description ?? this.description,
      isSystem: isSystem ?? this.isSystem,
      locationScope: locationScope ?? this.locationScope,
      permissionCodes: permissionCodes ?? this.permissionCodes,
      locationIds: locationIds ?? this.locationIds,
      memberCount: memberCount ?? this.memberCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Representation of a real team member record.
class TeamMemberRecord {
  final String id;
  final String? userId;
  final String fullName;
  final String email;
  final String? roleId;
  final String roleName;
  final String? locationId;
  final String locationName;
  final String status; // 'Active', 'Invited', 'Inactive', 'Removed'
  final DateTime? createdAt;
  final bool isCurrentUser;
  final String? phone;

  const TeamMemberRecord({
    required this.id,
    this.userId,
    required this.fullName,
    required this.email,
    this.roleId,
    required this.roleName,
    this.locationId,
    required this.locationName,
    required this.status,
    this.createdAt,
    this.isCurrentUser = false,
    this.phone,
  });
}

/// Representation of an authorization audit event.
class AuthAuditEvent {
  final String id;
  final String eventType;
  final String actorName;
  final String actorEmail;
  final String targetName;
  final String targetEmail;
  final String roleName;
  final String locationName;
  final Map<String, dynamic> beforeState;
  final Map<String, dynamic> afterState;
  final DateTime createdAt;

  const AuthAuditEvent({
    required this.id,
    required this.eventType,
    required this.actorName,
    required this.actorEmail,
    this.targetName = '',
    this.targetEmail = '',
    this.roleName = '',
    this.locationName = '',
    this.beforeState = const {},
    this.afterState = const {},
    required this.createdAt,
  });
}

/// Authoritative repository for roles, permissions, team directory, and audit logs.
class TeamRolesRepository extends ChangeNotifier {
  TeamRolesRepository({SupabaseClient? client}) : _clientOverride = client;
  static final TeamRolesRepository instance = TeamRolesRepository();

  final SupabaseClient? _clientOverride;
  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  String? get currentUserId => _client.auth.currentUser?.id;

  String _requireBusiness(String? businessId) {
    final id = businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (!CurrentBusinessService.isValidUuid(id)) {
      throw StateError('A valid business is required to read Settings.');
    }
    if (currentUserId == null) throw StateError('Sign in to read Settings.');
    return id!;
  }

  // Test overrides / mock fixtures
  static final List<AppRole> _testRoles = [];
  static final List<TeamMemberRecord> _testMembers = [];
  static final List<AuthAuditEvent> _testAuditEvents = [];
  static bool useTestingFixtures = false;

  @visibleForTesting
  static void setTestingFixtures({
    List<AppRole>? roles,
    List<TeamMemberRecord>? members,
    List<AuthAuditEvent>? auditEvents,
  }) {
    useTestingFixtures = true;
    _testRoles.clear();
    if (roles != null) _testRoles.addAll(roles);

    _testMembers.clear();
    if (members != null) _testMembers.addAll(members);

    _testAuditEvents.clear();
    if (auditEvents != null) _testAuditEvents.addAll(auditEvents);
  }

  @visibleForTesting
  static void clearTestingFixtures() {
    useTestingFixtures = false;
    _testRoles.clear();
    _testMembers.clear();
    _testAuditEvents.clear();
  }

  @visibleForTesting
  static void addLocalAuditEventForTesting(AuthAuditEvent event) {
    _testAuditEvents.add(event);
    useTestingFixtures = true;
  }

  @visibleForTesting
  static void clearLocalOverridesForTesting() {
    clearTestingFixtures();
  }

  /// System default roles matching migration 020 / 021.
  static List<AppRole> getCanonicalSystemRoles(String businessId) {
    return [
      AppRole(
        id: 'role_owner',
        businessId: businessId,
        name: 'Owner',
        description: 'Full business administration authority',
        isSystem: true,
        locationScope: 'all',
        permissionCodes: AppPermission.catalog.map((p) => p.code).toSet(),
        createdAt: DateTime(2026, 1, 1),
      ),
      AppRole(
        id: 'role_store_manager',
        businessId: businessId,
        name: 'Store Manager',
        description: 'Store operations, staff and catalog management',
        isSystem: true,
        locationScope: 'all',
        permissionCodes: {
          'inventory.view',
          'inventory.manage',
          'inventory.adjust',
          'inventory.import',
          'sales.view',
          'sales.create',
          'sales.hold',
          'sales.refund',
          'purchasing.view',
          'purchasing.manage',
          'purchasing.receive',
          'transfers.view',
          'transfers.manage',
          'customers.view',
          'customers.manage',
          'team.view',
          'team.manage',
          'insights.view',
          'settings.view',
        },
        createdAt: DateTime(2026, 1, 1),
      ),
      AppRole(
        id: 'role_inventory_staff',
        businessId: businessId,
        name: 'Inventory Staff',
        description: 'Stock counts, receiving & adjustments',
        isSystem: true,
        locationScope: 'all',
        permissionCodes: {
          'inventory.view',
          'inventory.manage',
          'inventory.adjust',
          'inventory.import',
          'purchasing.view',
          'purchasing.receive',
          'transfers.view',
          'transfers.manage',
        },
        createdAt: DateTime(2026, 1, 1),
      ),
      AppRole(
        id: 'role_cashier',
        businessId: businessId,
        name: 'Cashier',
        description: 'Front-of-house sales, POS checkout, customers',
        isSystem: true,
        locationScope: 'all',
        permissionCodes: {
          'sales.view',
          'sales.create',
          'sales.hold',
          'customers.view',
          'customers.manage',
          'inventory.view',
        },
        createdAt: DateTime(2026, 1, 1),
      ),
    ];
  }

  /// Fetches all roles for the specified business, populating permissions and member counts.
  Future<List<AppRole>> getRoles({String? businessId}) async {
    if (useTestingFixtures) {
      final id =
          businessId ?? CurrentBusinessService.instance.currentBusinessId;
      return _testRoles
          .where((role) => role.businessId == id)
          .toList(growable: false);
    }
    final bizId = _requireBusiness(businessId);
    final sb = _client;

    // 1. Fetch roles
    final rolesResp = await sb
        .from('roles')
        .select()
        .eq('business_id', bizId)
        .order('is_system', ascending: false)
        .order('name', ascending: true)
        .limit(200);

    final rolesData = List<Map<String, dynamic>>.from(
      rolesResp as List,
    ).where((row) => row['business_id'] == bizId).toList(growable: false);
    if (rolesData.isEmpty) {
      return const [];
    }

    final roleIds = [for (final row in rolesData) row['id'] as String];
    final selectedRoleIds = [
      for (final row in rolesData)
        if (row['location_scope'] == 'selected') row['id'] as String,
    ];
    final locationsByRole = <String, Set<String>>{};
    if (selectedRoleIds.isNotEmpty) {
      final assignments = await sb
          .from('role_locations')
          .select('role_id, location_id, locations!inner(business_id)')
          .inFilter('role_id', selectedRoleIds)
          .eq('locations.business_id', bizId)
          .limit(2000);
      for (final assignment in assignments) {
        final role = assignment['role_id'] as String;
        final location = assignment['location_id'] as String;
        locationsByRole.putIfAbsent(role, () => {}).add(location);
      }
    }

    // 2. Fetch role permissions with permission codes
    final rolePermsResp = await sb
        .from('role_permissions')
        .select('role_id, permissions(code)')
        .inFilter('role_id', roleIds)
        .limit(2000);

    final Map<String, Set<String>> permsByRole = {};
    for (final rp in List<Map<String, dynamic>>.from(rolePermsResp as List)) {
      final rId = rp['role_id'] as String?;
      final permObj = rp['permissions'] as Map<String, dynamic>?;
      final code = permObj?['code'] as String?;
      if (rId != null && code != null) {
        permsByRole.putIfAbsent(rId, () => <String>{}).add(code);
      }
    }

    // 3. Fetch active team members to calculate member count per role
    final membersResp = await sb
        .from('team_members')
        .select('role_id')
        .eq('business_id', bizId)
        .neq('status', 'removed')
        .limit(1000);

    final Map<String, int> countsByRole = {};
    for (final tm in List<Map<String, dynamic>>.from(membersResp as List)) {
      final rId = tm['role_id'] as String?;
      if (rId != null) {
        countsByRole[rId] = (countsByRole[rId] ?? 0) + 1;
      }
    }

    // 4. Assemble AppRole instances
    final List<AppRole> results = [];
    for (final row in rolesData) {
      final id = row['id'] as String;
      final name = row['name'] as String? ?? 'Role';
      final isSys = row['is_system'] as bool? ?? false;
      final scope = row['location_scope'] as String? ?? 'all';
      final desc =
          row['description'] as String? ??
          (name == 'Owner' ? 'Full business administration authority' : '');

      DateTime? cAt;
      if (row['created_at'] != null) {
        cAt = DateTime.tryParse(row['created_at'].toString());
      }
      DateTime? uAt;
      if (row['updated_at'] != null) {
        uAt = DateTime.tryParse(row['updated_at'].toString());
      }

      final perms = permsByRole[id] ?? <String>{};
      final count = countsByRole[id] ?? 0;

      results.add(
        AppRole(
          id: id,
          businessId: bizId,
          name: name,
          description: desc,
          isSystem: isSys,
          locationScope: scope,
          permissionCodes: perms,
          locationIds: locationsByRole[id]?.toList() ?? const [],
          memberCount: count,
          createdAt: cAt,
          updatedAt: uAt,
        ),
      );
    }

    return results;
  }

  /// Reads the directory through its authenticated, tenant-scoped RPC.
  Future<List<TeamMemberRecord>> getTeamMembers({String? businessId}) async {
    if (useTestingFixtures) return List.unmodifiable(_testMembers);
    final bizId = _requireBusiness(businessId);
    final sb = _client;
    final currentUserId = sb.auth.currentUser?.id;

    // Call canonical authorized RPC list_team_members
    final List<dynamic> rows = await sb.rpc(
      'list_team_members',
      params: {'p_business_id': bizId},
    );

    final List<TeamMemberRecord> members = [];
    for (final r in rows) {
      final row = r as Map<String, dynamic>;
      final userId = row['user_id'] as String?;
      final fullName = (row['full_name'] as String?)?.trim() ?? '';
      final email = (row['email'] as String?)?.trim() ?? '';
      final roleName = row['role_name'] as String? ?? 'Member';
      final locationId = row['location_id'] as String?;
      final name = row['location_name'] as String?;
      final locationName = locationId == null
          ? (row.containsKey('location_id')
                ? 'Not assigned'
                : 'Location unavailable')
          : (name == null || name == 'All Locations'
                ? 'Location unavailable'
                : name);
      final status = (row['status'] as String?) ?? 'Active';
      final createdAtStr = row['created_at'] as String?;
      final phone = (row['phone'] as String?)?.trim();

      members.add(
        TeamMemberRecord(
          id: row['id'] as String? ?? '',
          userId: userId,
          fullName: fullName.isNotEmpty
              ? fullName
              : (email.isNotEmpty ? email.split('@').first : 'Team Member'),
          email: email,
          roleId: row['role_id'] as String?,
          roleName: roleName,
          locationId: row['location_id'] as String?,
          locationName: locationName,
          status: status.isNotEmpty
              ? (status[0].toUpperCase() + status.substring(1).toLowerCase())
              : 'Active',
          createdAt: createdAtStr != null
              ? DateTime.tryParse(createdAtStr)
              : null,
          isCurrentUser: userId != null && userId == currentUserId,
          phone: phone != null && phone.isNotEmpty ? phone : null,
        ),
      );
    }

    return members;
  }

  static const _unconfirmedMemberChange =
      'The server did not confirm the member change. Reload Team Directory before trying again.';

  Future<void> changeTeamMemberRole({
    required String businessId,
    required String memberId,
    required String userId,
    required String roleId,
    required bool Function() isCurrentRequest,
  }) => _confirmMemberWrite(businessId, isCurrentRequest, (checkScope) async {
    final response = await _sendMemberMutation('update_team_member_role', {
      'p_business_id': businessId,
      'p_user_id': userId,
      'p_role_id': roleId,
    });
    checkScope();
    if (response is! Map ||
        response['success'] != true ||
        response['business_id'] != businessId ||
        response['user_id'] != userId ||
        response['role_id'] != roleId) {
      throw UnconfirmedWrite(_unconfirmedMemberChange);
    }
    final rows = await _client
        .from('team_members')
        .select('id, business_id, user_id, role_id, status')
        .eq('business_id', businessId)
        .eq('user_id', userId)
        .limit(2);
    if (rows.length != 1 ||
        rows.single['id'] != memberId ||
        rows.single['business_id'] != businessId ||
        rows.single['user_id'] != userId ||
        rows.single['role_id'] != roleId ||
        rows.single['status'] != 'active') {
      throw UnconfirmedWrite(_unconfirmedMemberChange);
    }
  });

  Future<void> removeTeamMember({
    required String businessId,
    required String userId,
    required bool Function() isCurrentRequest,
  }) => _confirmMemberWrite(businessId, isCurrentRequest, (checkScope) async {
    final response = await _sendMemberMutation('remove_team_member', {
      'p_business_id': businessId,
      'p_user_id': userId,
    });
    checkScope();
    if (response is! Map || response['success'] != true) {
      throw UnconfirmedWrite(_unconfirmedMemberChange);
    }

    // The installed RPC returns only success, including for a no-op.
    // A visible revoked membership is required in addition to team-row absence.
    final memberships = await _client
        .from('memberships')
        .select('business_id, user_id, status')
        .eq('business_id', businessId)
        .eq('user_id', userId)
        .limit(2);
    checkScope();
    if (memberships.length != 1 ||
        memberships.single['business_id'] != businessId ||
        memberships.single['user_id'] != userId ||
        memberships.single['status'] != 'revoked') {
      throw UnconfirmedWrite(_unconfirmedMemberChange);
    }
    final rows = await _client
        .from('team_members')
        .select('id')
        .eq('business_id', businessId)
        .eq('user_id', userId)
        .limit(1);
    if (rows.isNotEmpty) throw UnconfirmedWrite(_unconfirmedMemberChange);
  });

  // Only the mutation RPC can report a definitive write rejection.
  Future<Object?> _sendMemberMutation(
    String function,
    Map<String, dynamic> params,
  ) async {
    try {
      return await _client.rpc<Object?>(function, params: params);
    } on PostgrestException catch (error) {
      switch (error.code) {
        case '42501':
          throw StateError(
            'You do not have permission to make this member change.',
          );
        case 'PGRST202':
          throw StateError(
            'This action is unavailable on the connected server.',
          );
      }
      rethrow;
    }
  }

  Future<void> _confirmMemberWrite(
    String businessId,
    bool Function() isCurrentRequest,
    Future<void> Function(VoidCallback checkScope) perform,
  ) async {
    final actor = currentUserId;
    final generation = AuthService.authGeneration;
    void checkScope() {
      if (actor == null ||
          currentUserId != actor ||
          AuthService.authGeneration != generation ||
          CurrentBusinessService.instance.currentBusinessId != businessId ||
          !isCurrentRequest()) {
        throw UnconfirmedWrite(_unconfirmedMemberChange);
      }
    }

    try {
      checkScope();
      await perform(checkScope);
      checkScope();
    } on StateError {
      rethrow;
    } catch (_) {
      throw UnconfirmedWrite(_unconfirmedMemberChange);
    }
  }

  Future<List<Map<String, dynamic>>> getTeamInvitations({
    required String businessId,
  }) async {
    if (useTestingFixtures) return const [];
    final id = _requireBusiness(businessId);
    final List<dynamic> rows = await _client.rpc(
      'list_team_invitations',
      params: {'p_business_id': id},
    );
    final invitations = rows
        .cast<Map<String, dynamic>>()
        .where((row) => row['business_id'] == id)
        .toList();
    final missingScopeIds = [
      for (final row in invitations)
        if (row['location_id'] == null && row['location_was_assigned'] is! bool)
          row['id'] as String,
    ];
    if (missingScopeIds.isEmpty) return invitations;

    // A null location FK can also mean a previously assigned location was deleted.
    // The existing table policy exposes this flag only to the business owner.
    try {
      final scopeRows = await _client
          .from('business_invitations')
          .select('id, location_was_assigned')
          .eq('business_id', id)
          .inFilter('id', missingScopeIds)
          .limit(500);
      final scopes = {
        for (final row in scopeRows) row['id']: row['location_was_assigned'],
      };
      return [
        for (final row in invitations)
          {
            ...row,
            if (scopes[row['id']] is bool)
              'location_was_assigned': scopes[row['id']],
          },
      ];
    } on PostgrestException {
      return invitations;
    }
  }

  Future<({String id, String token})> createTeamInvitation({
    required String businessId,
    required String email,
    required String roleId,
    required String? locationId,
    required String phone,
  }) async {
    final response = await _client.rpc(
      'create_team_invitation',
      params: {
        'p_business_id': businessId,
        'p_email': email,
        'p_role_id': roleId,
        'p_location_id': locationId,
        'p_expires_in_days': 7,
        if (phone.isNotEmpty) 'p_phone': phone,
      },
    );
    if (response is Map &&
        response['success'] == true &&
        response['business_id'] == businessId &&
        response['email'] == email.toLowerCase() &&
        response['role_id'] == roleId &&
        response.containsKey('location_id') &&
        response['location_id'] == locationId &&
        response.containsKey('phone') &&
        response['phone'] == (phone.isEmpty ? null : phone)) {
      final id = response['invitation_id'];
      final token = response['raw_token'];
      if (id is String &&
          CurrentBusinessService.isValidUuid(id) &&
          token is String &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(token)) {
        return (id: id, token: token);
      }
    }
    throw StateError('The server did not confirm the invitation and its link.');
  }

  Future<void> revokeTeamInvitation(String invitationId) async {
    if (!CurrentBusinessService.isValidUuid(invitationId)) {
      throw ArgumentError('The invitation ID is unavailable.');
    }
    final response = await _client.rpc(
      'revoke_team_invitation',
      params: {'p_invitation_id': invitationId},
    );
    if (response is! Map ||
        response['success'] != true ||
        response['invitation_id'] != invitationId ||
        response['status'] != 'revoked') {
      throw StateError('The server did not confirm cancellation.');
    }
  }

  static const _unconfirmedRoleChange =
      'The server did not confirm the role change. Reload Roles & Permissions before trying again.';

  bool _isUuid(Object? value) =>
      value is String && CurrentBusinessService.isValidUuid(value);

  Map<String, Object> _grantParams(
    Set<String> codes,
    String scope,
    List<String> locationIds,
  ) {
    if (scope != 'all' && scope != 'selected') {
      throw ArgumentError('Choose a valid location scope.');
    }
    if (scope == 'selected' && !locationIds.every(_isUuid)) {
      throw ArgumentError('One or more selected locations are unavailable.');
    }
    return {
      'p_permission_codes': codes.toList()..sort(),
      'p_location_scope': scope,
      'p_location_ids': scope == 'selected'
          ? (locationIds.toSet().toList()..sort())
          : <String>[],
    };
  }

  Future<T> _roleWrite<T>(
    String? businessId,
    bool Function()? isCurrentRequest,
    Future<T> Function(
      String businessId,
      String actorId,
      VoidCallback checkScope,
    )
    perform,
  ) async {
    final biz = _requireBusiness(businessId);
    final actor = currentUserId!;
    final generation = AuthService.authGeneration;
    void checkScope() {
      if (CurrentBusinessService.instance.currentBusinessId != biz ||
          currentUserId != actor ||
          generation != AuthService.authGeneration ||
          !(isCurrentRequest?.call() ?? true)) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
    }

    checkScope();
    try {
      final result = await perform(biz, actor, checkScope);
      checkScope();
      notifyListeners();
      return result;
    } on StateError {
      rethrow;
    } catch (_) {
      throw UnconfirmedWrite(_unconfirmedRoleChange);
    }
  }

  Future<Object?> _sendRoleMutation(
    String function,
    Map<String, dynamic> params,
  ) async {
    try {
      return await _client.rpc<Object?>(function, params: params);
    } on PostgrestException catch (error) {
      switch (error.code) {
        case '42501':
          throw StateError('You do not have permission to change this role.');
        case '23503':
          if (error.message == 'This role is still referenced.') {
            throw StateError(
              'This role is assigned to team members or invitations.',
            );
          }
          break;
        case 'PGRST202':
          throw StateError(
            'This action is unavailable on the connected server.',
          );
      }
      rethrow;
    }
  }

  /// One PostgREST read confirms a consistent snapshot of the role and both sets.
  Future<AppRole> _readRoleSnapshot(
    String businessId,
    String roleId, {
    bool includeGrants = true,
  }) async {
    const header =
        'id,business_id,name,description,is_system,location_scope,created_at,updated_at';
    final rows = await _client
        .from('roles')
        .select(
          includeGrants
              ? '$header,role_permissions(permissions(code)),'
                    'role_locations(location_id,locations(business_id))'
              : header,
        )
        .eq('business_id', businessId)
        .eq('id', roleId)
        .limit(2);
    if (rows.length != 1) throw UnconfirmedWrite(_unconfirmedRoleChange);
    final row = rows.single;
    final name = row['name'];
    final description = row['description'];
    final isSystem = row['is_system'];
    final scope = row['location_scope'];
    final grants = includeGrants ? row['role_permissions'] : const [];
    final assignments = includeGrants ? row['role_locations'] : const [];
    if (row['id'] != roleId ||
        row['business_id'] != businessId ||
        name is! String ||
        name.trim().isEmpty ||
        (description != null && description is! String) ||
        isSystem is! bool ||
        (scope != 'all' && scope != 'selected') ||
        grants is! List ||
        assignments is! List) {
      throw UnconfirmedWrite(_unconfirmedRoleChange);
    }

    final codes = <String>{};
    for (final grant in grants) {
      final permission = grant is Map ? grant['permissions'] : null;
      final code = permission is Map ? permission['code'] : null;
      if (code is! String || code.isEmpty || !codes.add(code)) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
    }
    final ids = <String>{};
    for (final assignment in assignments) {
      final location = assignment is Map ? assignment['locations'] : null;
      final id = assignment is Map ? assignment['location_id'] : null;
      if (location is! Map ||
          location['business_id'] != businessId ||
          !_isUuid(id) ||
          !ids.add(id as String)) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
    }
    return AppRole(
      id: roleId,
      businessId: businessId,
      name: name,
      description: description as String? ?? '',
      isSystem: isSystem,
      locationScope: scope as String,
      permissionCodes: codes,
      locationIds: ids.toList(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
    );
  }

  void _requireSavedGrants(
    AppRole role,
    Set<String> expectedCodes,
    Map<String, Object> params,
  ) {
    if (role.locationScope != params['p_location_scope'] ||
        !setEquals(role.permissionCodes, expectedCodes) ||
        !setEquals(
          role.locationIds.toSet(),
          (params['p_location_ids'] as List<String>).toSet(),
        )) {
      throw UnconfirmedWrite(_unconfirmedRoleChange);
    }
  }

  /// Creates a role through the installed RPC and checks the persisted result.
  Future<AppRole> createCustomRole({
    required String businessId,
    required String name,
    required String description,
    required Set<String> permissionCodes,
    String locationScope = 'all',
    List<String> locationIds = const [],
    bool Function()? isCurrentRequest,
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 2) {
      throw Exception('Role name must be at least 2 characters long.');
    }
    final cleanDescription = description.trim().isEmpty
        ? 'Custom access role'
        : description.trim();
    final codes = Set<String>.of(permissionCodes);
    if (useTestingFixtures) {
      final existing = await getRoles(businessId: businessId);
      if (existing.any(
        (r) => r.name.trim().toLowerCase() == cleanName.toLowerCase(),
      )) {
        throw Exception('A role named "$cleanName" already exists.');
      }
      final role = AppRole(
        id: 'role_${DateTime.now().microsecondsSinceEpoch}',
        businessId: businessId,
        name: cleanName,
        description: cleanDescription,
        permissionCodes: codes,
        locationScope: locationScope,
        locationIds: locationScope == 'selected' ? [...locationIds] : const [],
      );
      _testRoles.add(role);
      notifyListeners();
      return role;
    }

    final grants = _grantParams(codes, locationScope, locationIds);
    return _roleWrite(businessId, isCurrentRequest, (biz, _, checkScope) async {
      final response = await _sendRoleMutation('create_custom_role', {
        'p_business_id': biz,
        'p_name': cleanName,
        'p_description': description.trim(),
        ...grants,
      });
      if (response is! Map ||
          !_isUuid(response['id']) ||
          response['business_id'] != biz ||
          response['name'] != cleanName ||
          response['description'] != cleanDescription ||
          response['is_system'] != false ||
          response['location_scope'] != locationScope) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
      checkScope();
      final role = await _readRoleSnapshot(biz, response['id'] as String);
      if (role.name != cleanName ||
          role.description != cleanDescription ||
          role.isSystem) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
      _requireSavedGrants(role, codes, grants);
      return role;
    });
  }

  /// Confirms the installed boolean receipt and exact persisted grants.
  Future<void> updateRolePermissions({
    required String roleId,
    required Set<String> permissionCodes,
    String? businessId,
    String locationScope = 'all',
    List<String> locationIds = const [],
    bool Function()? isCurrentRequest,
  }) async {
    final codes = Set<String>.of(permissionCodes);
    if (useTestingFixtures) {
      final existing = await getRoles(businessId: businessId);
      final role = existing.firstWhere(
        (r) => r.id == roleId,
        orElse: () => throw Exception('Role not found.'),
      );
      if (role.name.toLowerCase() == 'owner') {
        throw Exception('Owner permissions are permanently locked.');
      }
      _testRoles[_testRoles.indexOf(role)] = role.copyWith(
        permissionCodes: codes,
        locationScope: locationScope,
        locationIds: locationScope == 'selected' ? [...locationIds] : const [],
      );
      notifyListeners();
      return;
    }

    if (!_isUuid(roleId)) throw StateError('This role is unavailable.');
    final grants = _grantParams(codes, locationScope, locationIds);
    await _roleWrite(businessId, isCurrentRequest, (biz, _, checkScope) async {
      final before = await _readRoleSnapshot(biz, roleId, includeGrants: false);
      if (before.name.toLowerCase() == 'owner') {
        throw StateError('Owner permissions are permanently locked.');
      }
      checkScope();
      final receipt = await _sendRoleMutation('update_role_permissions', {
        'p_role_id': roleId,
        ...grants,
      });
      if (receipt != true) throw UnconfirmedWrite(_unconfirmedRoleChange);

      checkScope();
      final after = await _readRoleSnapshot(biz, roleId);
      if (after.name != before.name ||
          after.description != before.description ||
          after.isSystem != before.isSystem) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
      _requireSavedGrants(after, codes, grants);
    });
  }

  /// Requires a bound deletion receipt from the same transaction as its audit.
  Future<void> deleteCustomRole(
    String roleId, {
    String? businessId,
    bool Function()? isCurrentRequest,
  }) async {
    if (useTestingFixtures) {
      final roles = await getRoles(businessId: businessId);
      final role = roles.firstWhere(
        (r) => r.id == roleId,
        orElse: () => throw Exception('Role not found.'),
      );
      if (role.isSystem || role.memberCount > 0) {
        throw Exception('Protected or referenced roles cannot be deleted.');
      }
      _testRoles.remove(role);
      notifyListeners();
      return;
    }
    if (!_isUuid(roleId)) throw StateError('This role is unavailable.');
    await _roleWrite(businessId, isCurrentRequest, (
      biz,
      actor,
      checkScope,
    ) async {
      final role = await _readRoleSnapshot(biz, roleId, includeGrants: false);
      if (role.isSystem || role.name.toLowerCase() == 'owner') {
        throw StateError('System roles cannot be deleted.');
      }
      checkScope();
      final receipt = await _sendRoleMutation('delete_custom_role_confirmed', {
        'p_business_id': biz,
        'p_role_id': roleId,
      });
      if (receipt is! Map ||
          receipt['deleted'] != true ||
          receipt['business_id'] != biz ||
          receipt['role_id'] != roleId ||
          receipt['role_name'] != role.name ||
          receipt['actor_user_id'] != actor ||
          receipt['event_type'] != 'role.deleted' ||
          !_isUuid(receipt['audit_event_id'])) {
        throw UnconfirmedWrite(_unconfirmedRoleChange);
      }
      checkScope();
      final remaining = await _client
          .from('roles')
          .select('id')
          .eq('business_id', biz)
          .eq('id', roleId)
          .limit(1);
      if (remaining.isNotEmpty) throw UnconfirmedWrite(_unconfirmedRoleChange);
    });
  }

  /// Fetches real authorization audit events for business or role.
  Future<List<AuthAuditEvent>> getAuditEvents({
    String? businessId,
    String? roleId,
  }) async {
    if (useTestingFixtures) {
      if (roleId != null) {
        return _testAuditEvents
            .where(
              (e) =>
                  e.roleName.isNotEmpty &&
                  (e.beforeState['role_id'] == roleId ||
                      e.afterState['role_id'] == roleId),
            )
            .toList();
      }
      return List.unmodifiable(_testAuditEvents);
    }

    final bizId = _requireBusiness(businessId);
    final sb = _client;
    final List<dynamic> rows = await sb.rpc(
      'list_authorization_audit_events',
      params: {'p_business_id': bizId, 'p_role_id': roleId},
    );

    return rows.map((r) {
      final row = r as Map<String, dynamic>;
      final eventType = row['event_type'] as String? ?? '';
      final afterState = Map<String, dynamic>.from(
        (row['after_state'] as Map?) ?? const {},
      );
      final joinedRoleName = row['role_name'] as String? ?? '';
      return AuthAuditEvent(
        id: row['id'] as String? ?? '',
        eventType: eventType,
        actorName: row['actor_name'] as String? ?? 'Actor unavailable',
        actorEmail: row['actor_email'] as String? ?? '',
        targetName: row['target_name'] as String? ?? '',
        targetEmail: row['target_email'] as String? ?? '',
        roleName: joinedRoleName.isEmpty && eventType == 'role.deleted'
            ? afterState['role_name'] as String? ?? ''
            : joinedRoleName,
        locationName: row['location_name'] as String? ?? '',
        beforeState: Map<String, dynamic>.from(
          (row['before_state'] as Map?) ?? const {},
        ),
        afterState: afterState,
        createdAt: DateTime.parse(row['created_at'] as String),
      );
    }).toList();
  }
}
