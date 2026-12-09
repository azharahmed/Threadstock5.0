import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/network/unconfirmed_write.dart';
import '../../../../core/theme/threadstock_typography.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../data/team_roles_repository.dart';
import 'settings_read_scope.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class MemberItem {
  MemberItem({
    required this.name,
    required this.email,
    required this.role,
    required this.location,
    required this.status,
    required this.avatarAsset,
    this.isCurrentUser = false,
    this.isSelected = false,
    required this.systemRole,
    required this.primaryNode,
    required this.phone,
    required this.joinedOn,
    required this.permissions,
    this.id,
    this.userId,
    this.roleId,
    this.grantsVerified = false,
    this.operationalAccess,
  });

  String? id;
  String? userId;
  String? roleId;
  String name;
  final String email;
  String role;
  String location;
  String status;
  final String avatarAsset;
  final bool isCurrentUser;
  bool isSelected;
  String systemRole;
  String primaryNode;
  String phone;
  final String joinedOn;
  List<PermissionItem> permissions;
  bool grantsVerified;
  final String? operationalAccess;

  bool get isInvitation =>
      status.toLowerCase() == 'invited' || status.toLowerCase() == 'pending';
}

class PermissionItem {
  const PermissionItem({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}

class TeamAccessView extends StatefulWidget {
  const TeamAccessView({
    super.key,
    this.onInviteMember,
    this.onTabChanged,
    this.repository,
    this.locationsRepository,
  });

  final TeamRolesRepository? repository;
  final LocationRepository? locationsRepository;

  final VoidCallback? onInviteMember;
  final ValueChanged<String>? onTabChanged;

  static String normalizePhoneNumber(String countryCode, String rawNumber) {
    return _TeamAccessViewState.normalizePhoneNumber(countryCode, rawNumber);
  }

  static String? validatePhone(String countryCode, String rawNumber) {
    return _TeamAccessViewState.validatePhone(countryCode, rawNumber);
  }

  @override
  State<TeamAccessView> createState() => _TeamAccessViewState();
}

class _TeamAccessViewState extends State<TeamAccessView>
    with SettingsReadScope<TeamAccessView> {
  int _activeSubNavIndex =
      0; // 0: Team & Access, 1: Roles & Permissions, 2: Locations, 3: Integrations, 4: System
  String _selectedFilter = 'All';
  final TextEditingController _searchController = TextEditingController();

  int _selectedMemberIndex = 0;

  final Set<String> _selectedMemberIds = {};
  final Map<String, String> _invitationTokens = {};
  final Map<String, String> _invitedPhones = {};
  int _invitationScope = 0;
  bool _cancellingInvitations = false;

  final List<MemberItem> _members = [];
  List<AppRole> _roles = const [];
  int _memberWriteRevision = 0;
  bool _memberWritePending = false;
  bool _teamNeedsRefresh = false;
  bool _memberManageAllowed = false;

  String _getMemberKey(MemberItem m) => m.id ?? m.email.toLowerCase();

  bool get _canManageInvitations => _authorization.can('team.manage');

  bool _isCurrentInvitationAction(int scope) =>
      mounted && scope == _invitationScope && _canManageInvitations;

  String? _getInviteLink(MemberItem member) {
    if (!_canManageInvitations || !member.isInvitation) return null;
    final token = _invitationTokens[member.id];
    return token == null ? null : _inviteLink(token);
  }

  String _inviteLink(String token) =>
      'https://app.threadstock.com/invite/accept?token=$token';

  final _authorization = AuthorizationService.instance;
  bool _canReadDirectory = false;
  bool _isLoading = true;
  bool _readFailed = false;
  bool _serverDenied = false;

  TeamRolesRepository get _repository =>
      widget.repository ?? TeamRolesRepository.instance;

  @override
  void initState() {
    super.initState();
    _authorization.addListener(_authorizationChanged);
    reloadSettingsScope();
  }

  @override
  void reloadSettingsScope() {
    _invitationScope++;
    _cancellingInvitations = false;
    _memberWriteRevision++;
    _memberWritePending = false;
    _teamNeedsRefresh = false;
    _memberManageAllowed = _canManageInvitations;
    _roles = const [];
    _canReadDirectory = _authorization.canAny(const [
      'team.view',
      'team.manage',
    ]);
    _members.clear();
    _selectedMemberIds.clear();
    _invitationTokens.clear();
    _invitedPhones.clear();
    _selectedMemberIndex = 0;
    _loadRealTeamData();
  }

  void _authorizationChanged() {
    if (!mounted) return;
    if (_memberManageAllowed != _canManageInvitations) {
      _memberManageAllowed = _canManageInvitations;
      _memberWriteRevision++;
      _memberWritePending = false;
      _invitationScope++;
      _cancellingInvitations = false;
    }
    final allowed = _authorization.canAny(const ['team.view', 'team.manage']);
    if (allowed != _canReadDirectory) {
      reloadSettingsScope();
    } else {
      setState(() {});
    }
  }

  Future<void> _loadRealTeamData() async {
    final revision = beginSettingsRead();
    final bizId = settingsBusinessId;
    setState(() {
      _isLoading = _canReadDirectory && bizId != null;
      _readFailed = false;
      _serverDenied = false;
    });
    if (!_canReadDirectory || bizId == null) return;

    try {
      final records = await _repository.getTeamMembers(businessId: bizId);
      if (!isCurrentSettingsRead(revision)) return;
      final invitations = await _repository.getTeamInvitations(
        businessId: bizId,
      );
      if (!isCurrentSettingsRead(revision)) return;
      final roles = await _repository.getRoles(businessId: bizId);
      if (!isCurrentSettingsRead(revision)) return;
      List<StockLocation> locations = const [];
      if (invitations.any((row) => row['location_id'] != null) ||
          roles.any((role) => role.locationIds.isNotEmpty)) {
        try {
          locations = await (widget.locationsRepository ?? LocationRepository())
              .getLocations(
                businessId: bizId,
                onlyActive: false,
                requireFresh: true,
              );
        } catch (error, stackTrace) {
          // Keep confirmed directory data visible when location names cannot be resolved.
          AppLogger.swallowed('TeamAccessView', 'Handled exception in LocationRepository', error, stackTrace);
        }
      }
      if (!isCurrentSettingsRead(revision) || !_canReadDirectory) return;

      final rolesById = {for (final role in roles) role.id: role};
      final locationNames = {
        for (final location in locations)
          if (location.businessId == bizId) location.id: location.name,
      };
      final activeLocationNames = {
        for (final location in locations)
          if (location.businessId == bizId && location.status == 'active')
            location.id: location.name,
      };
      final realMembers = <MemberItem>[];
      for (final r in records) {
        final role = rolesById[r.roleId];
        realMembers.add(
          MemberItem(
            id: r.id,
            userId: r.userId,
            roleId: r.roleId,
            name: r.fullName,
            email: r.email,
            role: r.roleName,
            location: r.locationName,
            status: r.status,
            avatarAsset: '',
            isCurrentUser: r.isCurrentUser,
            systemRole: r.roleName,
            primaryNode: r.locationName,
            phone: r.phone ?? _invitedPhones[r.email.toLowerCase()] ?? '—',
            joinedOn: r.createdAt?.toIso8601String().split('T').first ?? '—',
            permissions: _permissionSummary(role),
            grantsVerified: role != null,
            operationalAccess: switch (role?.locationScope) {
              'all' => 'All Locations',
              'selected' when role!.locationIds.isEmpty =>
                'No locations assigned',
              'selected'
                  when role!.locationIds.every(
                    activeLocationNames.containsKey,
                  ) =>
                role.locationIds
                    .map((id) => activeLocationNames[id]!)
                    .join(', '),
              _ => null,
            },
          ),
        );
      }

      for (final row in invitations) {
        final rawStatus = (row['status'] as String?)?.toLowerCase();
        if (rawStatus != 'pending' && rawStatus != 'invited') continue;
        final email = row['email'] as String? ?? '';
        if (realMembers.any(
          (m) => m.email.toLowerCase() == email.toLowerCase(),
        ))
          continue;
        final roleId = row['role_id'] as String?;
        final role = rolesById[roleId];
        final roleName = role?.name ?? row['role_name'] as String? ?? 'Member';
        final locationId = row['location_id'] as String?;
        final locationName = locationId == null
            ? (row['location_was_assigned'] == false
                  ? 'All Locations'
                  : 'Location scope unavailable')
            : locationNames[locationId] ?? 'Location unavailable';
        realMembers.add(
          MemberItem(
            id: row['id'] as String?,
            roleId: roleId,
            name: email.split('@').first,
            email: email,
            role: roleName,
            location: locationName,
            status: 'Invited',
            avatarAsset: '',
            systemRole: roleName,
            primaryNode: locationName,
            phone:
                (row['phone'] as String?)?.trim() ??
                _invitedPhones[email.toLowerCase()] ??
                '—',
            joinedOn: (row['created_at'] as String?)?.split('T').first ?? '—',
            permissions: _permissionSummary(role),
            grantsVerified: role != null,
          ),
        );
      }

      setState(() {
        _roles = roles.where((role) => role.businessId == bizId).toList();
        _members
          ..clear()
          ..addAll(realMembers);
        _selectedMemberIndex = _members.isEmpty
            ? 0
            : _selectedMemberIndex.clamp(0, _members.length - 1);
        _isLoading = false;
        _teamNeedsRefresh = false;
      });
    } catch (error) {
      if (!isCurrentSettingsRead(revision) || !_canReadDirectory) return;
      setState(() {
        _roles = const [];
        _members.clear();
        _selectedMemberIds.clear();
        _isLoading = false;
        _serverDenied = error is PostgrestException && error.code == '42501';
        _readFailed = !_serverDenied;
      });
    }
  }

  List<PermissionItem> _permissionSummary(AppRole? role) {
    if (role == null) return const [];
    final catalog = {
      for (final permission in AppPermission.catalog)
        permission.code: permission,
    };
    return [
      for (final code in role.permissionCodes.toList()..sort())
        PermissionItem(
          title: catalog[code]?.name ?? code,
          subtitle: code,
          icon: Icons.check_circle_outline_rounded,
        ),
    ];
  }

  @override
  void dispose() {
    _authorization.removeListener(_authorizationChanged);
    _searchController.dispose();
    super.dispose();
  }

  MemberItem get _selectedMember =>
      _members[_selectedMemberIndex.clamp(0, _members.length - 1)];

  bool _canChangeMemberRole(MemberItem member) =>
      _canChangeMember(member) &&
      member.status == 'Active' &&
      _roles.any((role) => role.id != member.roleId);

  bool _canRemoveMember(MemberItem member) =>
      _canChangeMember(member) && member.role.toLowerCase() != 'owner';

  bool _canChangeMember(MemberItem member) =>
      _canManageInvitations &&
      !_memberWritePending &&
      !_teamNeedsRefresh &&
      _members.contains(member) &&
      CurrentBusinessService.isValidUuid(settingsBusinessId) &&
      !member.isInvitation &&
      !member.isCurrentUser &&
      CurrentBusinessService.isValidUuid(member.id) &&
      CurrentBusinessService.isValidUuid(member.userId);

  bool _isCurrentMemberWrite(int revision) =>
      mounted && revision == _memberWriteRevision && _canManageInvitations;

  Future<void> _showChangeRoleDialog(MemberItem member) async {
    if (!_canChangeMemberRole(member)) return;
    final business = settingsBusinessId!;
    final revision = _memberWriteRevision;
    final availableRoles = _roles
        .where(
          (role) => role.businessId == business && role.id != member.roleId,
        )
        .toList();
    AppRole? selected;

    final role = await showDialog<AppRole>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Change Role & Permissions'),
          content: SizedBox(
            width: 420,
            child: DropdownButtonFormField<String>(
              decoration: InputDecoration(
                labelText: 'New role for ${member.name}',
              ),
              isExpanded: true,
              items: [
                for (final role in availableRoles)
                  DropdownMenuItem(
                    value: role.id,
                    child: Text(role.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => setDialogState(() {
                selected = availableRoles.firstWhere((role) => role.id == id);
              }),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected == null
                  ? null
                  : () => Navigator.of(ctx).pop(selected),
              child: const Text('Apply Role'),
            ),
          ],
        ),
      ),
    );

    if (role == null ||
        !_isCurrentMemberWrite(revision) ||
        !_canChangeMemberRole(member)) {
      return;
    }
    await _runMemberWrite(
      revision,
      'Role changed to ${role.name} for ${member.name}.',
      (isCurrent) => _repository.changeTeamMemberRole(
        businessId: business,
        memberId: member.id!,
        userId: member.userId!,
        roleId: role.id,
        isCurrentRequest: isCurrent,
      ),
    );
  }

  Future<void> _removeMember(MemberItem member) async {
    if (!_canRemoveMember(member)) return;
    final business = settingsBusinessId!;
    final revision = _memberWriteRevision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Team Member'),
        content: Text(
          'Remove ${member.name} (${member.email})? They will lose access to this business.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove Member'),
          ),
        ],
      ),
    );

    if (confirmed != true ||
        !_isCurrentMemberWrite(revision) ||
        !_canRemoveMember(member)) {
      return;
    }
    await _runMemberWrite(
      revision,
      'Removed ${member.name} from the team.',
      (isCurrent) => _repository.removeTeamMember(
        businessId: business,
        userId: member.userId!,
        isCurrentRequest: isCurrent,
      ),
      removedMemberKey: _getMemberKey(member),
    );
  }

  Future<void> _runMemberWrite(
    int revision,
    String success,
    Future<void> Function(bool Function()) perform, {
    String? removedMemberKey,
  }) async {
    bool isCurrent() => _isCurrentMemberWrite(revision);
    setState(() => _memberWritePending = true);
    try {
      await perform(isCurrent);
      if (!isCurrent()) return;
      _selectedMemberIds.remove(removedMemberKey);
      await _loadRealTeamData();
      if (!mounted || !isCurrent()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success),
          backgroundColor: const Color(0xFF15803D),
        ),
      );
    } on StateError catch (error) {
      if (!mounted || !isCurrent()) return;
      if (error is UnconfirmedWrite) setState(() => _teamNeedsRefresh = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } finally {
      if (isCurrent()) setState(() => _memberWritePending = false);
    }
  }

  void _showAllPermissionsDialog(MemberItem member) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE5DACD)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBF4EB),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.shield_outlined,
                            size: 20,
                            color: Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${member.role} Permissions',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (member.permissions.isEmpty)
                  Text(
                    member.grantsVerified
                        ? 'No grants assigned to this role.'
                        : 'Role grants unavailable.',
                  ),
                for (final perm in member.permissions) ...[
                  _buildPermissionItem(perm),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                      ),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<MemberItem> get _filteredMembers {
    final q = _searchController.text.trim().toLowerCase();
    return _members.where((m) {
      if (_selectedFilter == 'Store Managers' &&
          !m.role.toLowerCase().contains('manager')) {
        return false;
      }
      if (_selectedFilter == 'Inventory Staff' &&
          !m.role.toLowerCase().contains('inventory')) {
        return false;
      }
      if (_selectedFilter == 'Cashier' &&
          !m.role.toLowerCase().contains('cashier')) {
        return false;
      }
      if (_selectedFilter == 'Inactive' &&
          m.status.toLowerCase() != 'inactive') {
        return false;
      }

      if (q.isNotEmpty) {
        final match =
            m.name.toLowerCase().contains(q) ||
            m.email.toLowerCase().contains(q) ||
            m.role.toLowerCase().contains(q) ||
            m.location.toLowerCase().contains(q) ||
            m.phone.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_authorization.isLoading || _isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (settingsBusinessId == null) {
      return const Center(
        child: Text('Select a business to view Team Directory.'),
      );
    }
    if (_authorization.lastError != null) {
      return const Center(
        child: Text('Team Directory access could not be verified.'),
      );
    }
    if (!_canReadDirectory || _serverDenied) {
      return const Center(child: Text('Team Directory access denied'));
    }
    if (_readFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load Team Directory.'),
            TextButton(
              onPressed: _loadRealTeamData,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Sub-Navigation Tabs
          _buildSubNavTabs(),
          const SizedBox(height: 22),

          // 2. Title Row & Invite Button
          _buildTitleRow(),
          if (_teamNeedsRefresh)
            Row(
              children: [
                const Expanded(
                  child: Text('The last team change was not confirmed.'),
                ),
                TextButton(
                  onPressed: _loadRealTeamData,
                  child: const Text('Refresh Team Directory'),
                ),
              ],
            ),
          const SizedBox(height: 18),

          // 3. Filter Pills & Search
          _buildFiltersRow(),
          const SizedBox(height: 16),

          // 4. Two-Column Layout: Table + Member Details Inspector
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left: Team Members Table
              Expanded(child: _buildMembersTable()),
              const SizedBox(width: 20),

              // Right: Member Details Card
              if (_members.isNotEmpty)
                SizedBox(width: 360, child: _buildMemberDetailsCard()),
            ],
          ),
          const SizedBox(height: 36),
        ],
      ),
    );
  }

  // 1. Sub-Navigation Tabs
  Widget _buildSubNavTabs() {
    final tabs = ['Team', 'Roles & Permissions', 'Locations'];

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            _buildSubNavTabItem(tabs[i], i),
            if (i < tabs.length - 1) const SizedBox(width: 26),
          ],
        ],
      ),
    );
  }

  Widget _buildSubNavTabItem(String title, int index) {
    final isActive = _activeSubNavIndex == index;
    return InkWell(
      onTap: () {
        setState(() => _activeSubNavIndex = index);
        if (index == 0) {
          widget.onTabChanged?.call('team_directory');
        } else if (index == 1) {
          widget.onTabChanged?.call('roles_permissions');
        } else if (index == 2) {
          widget.onTabChanged?.call('locations');
        }
      },
      child: Container(
        padding: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? const Color(0xFFD97706) : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? const Color(0xFF181513) : const Color(0xFF6B7280),
          ),
        ),
      ),
    );
  }

  // 2. Title Row & Invite Button
  Widget _buildTitleRow() {
    final activeCount = _members
        .where((m) => m.status.toLowerCase() == 'active')
        .length;
    final invitedCount = _members
        .where(
          (m) =>
              m.status.toLowerCase() == 'invited' ||
              m.status.toLowerCase() == 'pending',
        )
        .length;
    final String badgeText;
    if (invitedCount > 0) {
      badgeText = '$activeCount active • $invitedCount invited';
    } else {
      badgeText = '$activeCount ${activeCount == 1 ? "member" : "members"}';
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Team Directory',
                  style: ThreadStockTypography.pageTitle(context),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    badgeText,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF2563EB),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Manage your team members, roles and access across all locations.',
              style: ThreadStockTypography.pageSubtitle(context),
            ),
          ],
        ),
        if (AuthorizationService.instance.can('team.manage'))
          ElevatedButton.icon(
            onPressed: _teamNeedsRefresh
                ? null
                : widget.onInviteMember ?? _showInviteModal,
            icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
            label: const Text('Invite Member'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              elevation: 0,
            ),
          ),
      ],
    );
  }

  // 3. Filter Pills & Search
  Widget _buildFiltersRow() {
    final filters = [
      'All',
      'Store Managers',
      'Inventory Staff',
      'Cashier',
      'Inactive',
    ];

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in filters) ...[
                _buildFilterPill(f),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        Container(
          width: 220,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const Icon(
                Icons.search_rounded,
                size: 16,
                color: Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF1E293B),
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search members...',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF9CA3AF),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterPill(String filter) {
    final isSelected = _selectedFilter == filter;
    return InkWell(
      onTap: () => setState(() => _selectedFilter = filter),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF18181B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF18181B)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          filter,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF374151),
          ),
        ),
      ),
    );
  }

  String _getFilterEmptyTitle(String filter) {
    switch (filter) {
      case 'Store Managers':
        return 'No Store Managers yet';
      case 'Inventory Staff':
        return 'No Inventory Staff yet';
      case 'Cashier':
        return 'No Cashiers yet';
      case 'Inactive':
        return 'No Inactive Members';
      default:
        return 'No team members found';
    }
  }

  String _getFilterEmptySubtitle(String filter) {
    switch (filter) {
      case 'Store Managers':
        return 'Invite someone to manage this location.';
      case 'Inventory Staff':
        return 'Invite someone to handle inventory and cycle counts.';
      case 'Cashier':
        return 'Invite someone to handle point-of-sale checkout.';
      case 'Inactive':
        return 'All team members currently have active authorization.';
      default:
        return _searchController.text.isNotEmpty
            ? 'No members match "${_searchController.text.trim()}".'
            : 'Invite someone to join this workspace.';
    }
  }

  String _getPreselectedRoleForFilter(String filter) {
    switch (filter) {
      case 'Store Managers':
        return 'Store Manager';
      case 'Inventory Staff':
        return 'Inventory Staff';
      case 'Cashier':
        return 'Cashier';
      default:
        return 'Store Manager';
    }
  }

  // 4. Team Members Table
  Widget _buildMembersTable() {
    final filtered = _filteredMembers;

    if (filtered.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _selectedFilter == 'Inactive'
                  ? Icons.check_circle_outline_rounded
                  : Icons.people_outline_rounded,
              size: 44,
              color: const Color(0xFF94A3B8),
            ),
            const SizedBox(height: 14),
            Text(
              _getFilterEmptyTitle(_selectedFilter),
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _getFilterEmptySubtitle(_selectedFilter),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
            if (_selectedFilter != 'Inactive' && _canManageInvitations) ...[
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _teamNeedsRefresh ? null : () => _showInviteModal(
                  preselectedRole: _getPreselectedRoleForFilter(
                    _selectedFilter,
                  ),
                ),
                icon: const Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: Colors.white,
                ),
                label: const Text('Invite Member'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final visibleKeys = filtered.map(_getMemberKey).toSet();
    final selectedVisibleCount = visibleKeys
        .where((k) => _selectedMemberIds.contains(k))
        .length;
    final isAllVisibleSelected =
        visibleKeys.isNotEmpty && selectedVisibleCount == visibleKeys.length;
    final isPartiallySelected =
        selectedVisibleCount > 0 && selectedVisibleCount < visibleKeys.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBulkActionBar(),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              // Table Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    // Header Checkbox with 3 states
                    SizedBox(
                      width: 24,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            if (isAllVisibleSelected) {
                              _selectedMemberIds.removeAll(visibleKeys);
                            } else {
                              _selectedMemberIds.addAll(visibleKeys);
                            }
                          });
                        },
                        child: Icon(
                          isAllVisibleSelected
                              ? Icons.check_box_rounded
                              : (isPartiallySelected
                                    ? Icons.indeterminate_check_box_rounded
                                    : Icons.check_box_outline_blank),
                          size: 16,
                          color: (isAllVisibleSelected || isPartiallySelected)
                              ? const Color(0xFF181513)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 32,
                      child: Text(
                        'Member',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 20,
                      child: Text(
                        'Role',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 24,
                      child: Text(
                        'Location',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 14,
                      child: Text(
                        'Status',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    const SizedBox(
                      width: 32,
                      child: Text(
                        'Actions',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),

              // Rows
              for (int i = 0; i < filtered.length; i++) ...[
                _buildTableRow(i, filtered[i]),
                if (i < filtered.length - 1)
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
              ],

              // Footer Pagination
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Showing 1–${filtered.length} of ${_members.length} ${_members.length == 1 ? "person" : "people"}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBulkActionBar() {
    if (_selectedMemberIds.isEmpty) return const SizedBox.shrink();

    final selectedMembers = _members
        .where((m) => _selectedMemberIds.contains(_getMemberKey(m)))
        .toList();
    final count = selectedMembers.length;
    final allInvited = selectedMembers.every(
      (m) =>
          m.status.toLowerCase() == 'invited' ||
          m.status.toLowerCase() == 'pending',
    );
    final allActive = selectedMembers.every(
      (m) => m.status.toLowerCase() == 'active',
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF181513),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count ${count == 1 ? 'member' : 'members'} selected',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            TextButton(
              onPressed: () {
                setState(() => _selectedMemberIds.clear());
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF94A3B8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Clear selection'),
            ),
            const SizedBox(width: 16),
            if (allInvited && _canManageInvitations) ...[
              _buildBulkButton(
                icon: Icons.refresh_rounded,
                label: 'Resend unavailable',
                onTap: null,
              ),
              const SizedBox(width: 8),
              if (count == 1) ...[
                _buildBulkButton(
                  icon: Icons.link_rounded,
                  label: 'Copy Invite Link',
                  onTap: _getInviteLink(selectedMembers.first) == null
                      ? null
                      : () => _copyInviteLinkForMember(selectedMembers.first),
                ),
                const SizedBox(width: 8),
              ],
              _buildBulkButton(
                icon: Icons.cancel_outlined,
                label: 'Cancel Invitation',
                isDestructive: true,
                onTap: () => _cancelInvitations(selectedMembers),
              ),
            ] else if (allActive && _canManageInvitations) ...[
              _buildBulkButton(
                icon: Icons.shield_outlined,
                label: count == 1
                    ? 'Change Role'
                    : 'Bulk role change unavailable',
                onTap: count == 1 && _canChangeMemberRole(selectedMembers.first)
                    ? () => _showChangeRoleDialog(selectedMembers.first)
                    : null,
              ),
              const SizedBox(width: 8),
              _buildBulkButton(
                icon: Icons.location_on_outlined,
                label: 'Location change unavailable',
                onTap: null,
              ),
              const SizedBox(width: 8),
              _buildBulkButton(
                icon: Icons.block_rounded,
                label: 'Deactivation unavailable',
                onTap: null,
              ),
            ] else if (!allInvited) ...[
              if (_canManageInvitations)
                _buildBulkButton(
                  icon: Icons.delete_outline_rounded,
                  label: 'Cancel selected invitations',
                  isDestructive: true,
                  onTap: () => _cancelInvitations(
                    selectedMembers.where((m) => m.isInvitation).toList(),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBulkButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool isDestructive = false,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(
        icon,
        size: 14,
        color: isDestructive ? const Color(0xFFFCA5A5) : Colors.white,
      ),
      label: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: isDestructive ? const Color(0xFFFCA5A5) : Colors.white,
        ),
      ),
      style: OutlinedButton.styleFrom(
        side: BorderSide(
          color: isDestructive
              ? const Color(0xFFDC2626)
              : const Color(0xFF3F3F46),
        ),
        backgroundColor: isDestructive
            ? const Color(0xFF7F1D1D).withValues(alpha: 0.3)
            : const Color(0xFF27272A),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: Size.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    );
  }

  Future<void> _cancelInvitations(List<MemberItem> members) async {
    if (!_canManageInvitations || _cancellingInvitations || _teamNeedsRefresh || members.isEmpty) {
      return;
    }
    final scope = _invitationScope;
    final single = members.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(single ? 'Cancel invitation?' : 'Cancel Invitations'),
        content: Text(
          single
              ? '${members.single.email} will no longer be able to use this invitation link.'
              : 'Cancel ${members.length} pending invitations?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Invitation'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(single ? 'Cancel Invitation' : 'Cancel Invitations'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !_isCurrentInvitationAction(scope) ||
        _cancellingInvitations) {
      return;
    }

    setState(() => _cancellingInvitations = true);
    final results = <String>[];
    try {
      for (final member in members) {
        if (!_isCurrentInvitationAction(scope)) return;
        final id = member.id;
        String outcome;
        if (id == null || !member.isInvitation) {
          outcome = 'Invitation unavailable';
        } else {
          try {
            await _repository.revokeTeamInvitation(id);
            if (!_isCurrentInvitationAction(scope)) return;
            _invitationTokens.remove(id);
            _selectedMemberIds.remove(_getMemberKey(member));
            outcome = 'Cancelled';
          } on PostgrestException catch (error) {
            outcome = switch (error.code) {
              '42501' => 'Permission denied',
              '22023' => 'No longer pending',
              'P0002' => 'Invitation unavailable',
              _ => 'Cancellation not confirmed',
            };
          } catch (_) {
            outcome = 'Cancellation not confirmed';
          }
        }
        results.add('${member.email} — $outcome');
      }
      if (!_isCurrentInvitationAction(scope)) return;
      await _loadRealTeamData();
      if (!_isCurrentInvitationAction(scope)) return;
      _selectedMemberIds.retainAll(_members.map(_getMemberKey).toSet());
    } finally {
      if (mounted && scope == _invitationScope) {
        setState(() => _cancellingInvitations = false);
      }
    }

    if (!mounted) return;
    if (single) {
      _showInvitationFeedback(results.single);
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Invitation cancellation results'),
          content: SingleChildScrollView(child: Text(results.join('\n'))),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _copyInviteLinkForMember(MemberItem member) async {
    final link = _getInviteLink(member);
    if (link != null) await _copyInviteLink(link);
  }

  Future<void> _copyInviteLink(String link) async {
    final scope = _invitationScope;
    if (!_isCurrentInvitationAction(scope)) return;
    try {
      await Clipboard.setData(ClipboardData(text: link));
      if (_isCurrentInvitationAction(scope)) {
        _showInvitationFeedback('Invite link copied');
      }
    } catch (_) {
      if (_isCurrentInvitationAction(scope)) {
        _showInvitationFeedback('Could not copy the invite link.');
      }
    }
  }

  void _showInvitationFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFF181513),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _buildTableRow(int index, MemberItem item) {
    final memberKey = _getMemberKey(item);
    final isChecked = _selectedMemberIds.contains(memberKey);
    final isFocused = _selectedMemberIndex == index;

    return ThreadStockHoverRow(
      isSelected: isFocused,
      onTap: () {
        // Row click opens Member Details in inspector without changing checkbox
        setState(() {
          _selectedMemberIndex = index;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Checkbox: Clicking toggles selection independently from row focus
            SizedBox(
              width: 24,
              child: InkWell(
                onTap: () {
                  setState(() {
                    if (_selectedMemberIds.contains(memberKey)) {
                      _selectedMemberIds.remove(memberKey);
                    } else {
                      _selectedMemberIds.add(memberKey);
                    }
                  });
                },
                child: Icon(
                  isChecked
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank,
                  size: 16,
                  color: isChecked
                      ? const Color(0xFF181513)
                      : const Color(0xFFCBD5E1),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Avatar + Name + Subtitle (Email) + You badge
            Expanded(
              flex: 32,
              child: Row(
                children: [
                  ClipOval(
                    child: Image.asset(
                      item.avatarAsset,
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        width: 32,
                        height: 32,
                        color: const Color(0xFFF1F5F9),
                        child: const Icon(
                          Icons.person,
                          size: 18,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                item.name,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF111827),
                                ),
                              ),
                            ),
                            if (item.isCurrentUser) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'You',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          item.email,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Role
            Expanded(
              flex: 20,
              child: Text(
                item.role,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF374151),
                ),
              ),
            ),

            // Location
            Expanded(
              flex: 24,
              child: Text(
                item.location,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF374151),
                ),
              ),
            ),

            // Status
            Expanded(
              flex: 14,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: item.status == 'Active'
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    item.status,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: item.status == 'Active'
                          ? const Color(0xFF15803D)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ),
            ),

            // Actions
            if (AuthorizationService.instance.can('team.manage'))
              PopupMenuButton<String>(
                tooltip: 'Member Options',
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  size: 16,
                  color: Color(0xFF9CA3AF),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onSelected: (val) {
                  if (val == 'copy_link') {
                    _copyInviteLinkForMember(item);
                  } else if (val == 'cancel_invite') {
                    _cancelInvitations([item]);
                  } else if (val == 'role') {
                    _showChangeRoleDialog(item);
                  } else if (val == 'remove') {
                    _removeMember(item);
                  }
                },
                itemBuilder: (context) {
                  if (item.isInvitation) {
                    return [
                      PopupMenuItem(
                        value: 'copy_link',
                        enabled: _getInviteLink(item) != null,
                        child: const Row(
                          children: [
                            Icon(
                              Icons.link_rounded,
                              size: 16,
                              color: Color(0xFF374151),
                            ),
                            SizedBox(width: 8),
                            Text('Copy Invite Link'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        enabled: false,
                        child: Row(
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 16,
                              color: Color(0xFF374151),
                            ),
                            SizedBox(width: 8),
                            Text('Resend unavailable'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'cancel_invite',
                        child: Row(
                          children: [
                            Icon(
                              Icons.cancel_outlined,
                              size: 16,
                              color: Color(0xFFDC2626),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Cancel Invitation',
                              style: TextStyle(color: Color(0xFFDC2626)),
                            ),
                          ],
                        ),
                      ),
                    ];
                  }

                  return [
                    const PopupMenuItem(
                      enabled: false,
                      child: Text('Edit Member unavailable'),
                    ),
                    PopupMenuItem(
                      value: 'role',
                      enabled: _canChangeMemberRole(item),
                      child: const Text('Change Role & Permissions'),
                    ),
                    const PopupMenuItem(
                      enabled: false,
                      child: Text('Deactivate / Reactivate unavailable'),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      enabled: _canRemoveMember(item),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: Color(0xFFDC2626),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Remove Member',
                            style: TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ],
                      ),
                    ),
                  ];
                },
              ),
          ],
        ),
      ),
    );
  }

  // 5. Right Member Details Inspector Card
  Widget _buildMemberDetailsCard() {
    final member = _selectedMember;
    final isInvited = member.isInvitation;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Member Details',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 16),

          // Member Info with Large Avatar
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  member.avatarAsset,
                  width: 80,
                  height: 80,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    width: 80,
                    height: 80,
                    color: const Color(0xFFF1F5F9),
                    child: const Icon(
                      Icons.person,
                      size: 40,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            member.name,
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF111827),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: member.status == 'Active'
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            member.status,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: member.status == 'Active'
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      member.email,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      member.systemRole,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF374151),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 16),

          // Metadata Details List
          _buildMetaRow(
            Icons.person_outline_rounded,
            'System Role',
            member.systemRole,
          ),
          const SizedBox(height: 12),
          _buildMetaRow(
            Icons.place_outlined,
            isInvited ? 'Invitation location' : 'Member location',
            member.primaryNode,
            isHighlighted: true,
          ),
          const SizedBox(height: 12),
          if (!isInvited) ...[
            _buildMetaRow(
              Icons.location_on_outlined,
              'Operational access',
              member.operationalAccess ?? 'Operational access unavailable',
            ),
            const SizedBox(height: 12),
          ],
          _buildMetaRow(Icons.phone_outlined, 'Phone', member.phone),
          const SizedBox(height: 12),
          _buildMetaRow(
            Icons.calendar_today_outlined,
            'Joined On',
            member.joinedOn,
          ),

          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 16),

          // Explicit System Permissions
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Explicit System Permissions',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
              ),
              InkWell(
                onTap: () => _showAllPermissionsDialog(member),
                child: Text(
                  'View All',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (member.permissions.isEmpty)
            Text(
              member.grantsVerified
                  ? 'No grants assigned to this role.'
                  : 'Role grants unavailable.',
            ),
          for (final perm in member.permissions) ...[
            _buildPermissionItem(perm),
            const SizedBox(height: 10),
          ],

          const SizedBox(height: 14),

          // Buttons
          Builder(
            builder: (context) {
              if (isInvited) {
                if (!_canManageInvitations) return const SizedBox.shrink();
                return Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _getInviteLink(member) == null
                            ? null
                            : () => _copyInviteLinkForMember(member),
                        icon: const Icon(Icons.link_rounded, size: 14),
                        label: const Text('Copy Invite Link'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF374151),
                          side: const BorderSide(color: Color(0xFFD1D5DB)),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.refresh_rounded, size: 14),
                        label: const Text('Resend unavailable'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF374151),
                          side: const BorderSide(color: Color(0xFFD1D5DB)),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: () => _cancelInvitations([member]),
                        icon: const Icon(
                          Icons.cancel_outlined,
                          size: 15,
                          color: Color(0xFFDC2626),
                        ),
                        label: const Text('Cancel Invite'),
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFFFEF2F2),
                          foregroundColor: const Color(0xFFDC2626),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: const BorderSide(color: Color(0xFFFEE2E2)),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }

              return Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _canChangeMemberRole(member)
                          ? () => _showChangeRoleDialog(member)
                          : null,
                      icon: const Icon(Icons.shield_outlined, size: 14),
                      label: const Text('Change Role & Permissions'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('Deactivate / Reactivate unavailable'),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMetaRow(
    IconData icon,
    String label,
    String value, {
    bool isHighlighted = false,
  }) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF64748B)),
        const SizedBox(width: 8),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF64748B),
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isHighlighted
                  ? const Color(0xFFD97706)
                  : const Color(0xFF111827),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionItem(PermissionItem item) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Icon(item.icon, size: 15, color: const Color(0xFF475569)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
              ),
              Text(
                item.subtitle,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _getDefaultCountryCode() {
    final bizCountry =
        CurrentBusinessService.instance.currentBusiness?.countryCode
            .toUpperCase() ??
        '';
    switch (bizCountry) {
      case 'US':
      case 'CA':
        return '+1';
      case 'GB':
      case 'UK':
        return '+44';
      case 'AE':
        return '+971';
      case 'SG':
        return '+65';
      case 'AU':
        return '+61';
      case 'DE':
        return '+49';
      case 'FR':
        return '+33';
      case 'IN':
      default:
        return '+91';
    }
  }

  static String normalizePhoneNumber(String countryCode, String rawNumber) {
    final trimmed = rawNumber.trim();
    if (trimmed.isEmpty) return '';

    // Strip whitespace, dashes, parentheses, dots
    final clean = trimmed.replaceAll(RegExp(r'[\s\-\(\)\.]'), '');
    if (clean.isEmpty) return '';

    if (clean.startsWith('+')) {
      return clean;
    }

    final prefix = countryCode.startsWith('+') ? countryCode : '+$countryCode';
    final codeWithoutPlus = prefix.replaceFirst('+', '');

    if (clean.startsWith(codeWithoutPlus) &&
        clean.length > codeWithoutPlus.length + 6) {
      return '+$clean';
    }

    final digits = clean.startsWith('0') ? clean.substring(1) : clean;
    return '$prefix$digits';
  }

  static String? validatePhone(String countryCode, String rawNumber) {
    final trimmed = rawNumber.trim();
    if (trimmed.isEmpty) return null; // Mobile is optional

    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (countryCode == '+91') {
      final localDigits = digits.startsWith('91') && digits.length == 12
          ? digits.substring(2)
          : (digits.startsWith('0') && digits.length == 11
                ? digits.substring(1)
                : digits);
      if (localDigits.length != 10) {
        return 'Please enter a valid 10-digit mobile number';
      }
    } else {
      if (digits.length < 7 || digits.length > 15) {
        return 'Please enter a valid phone number (7–15 digits)';
      }
    }
    return null;
  }

  MemberItem? _findDuplicatePendingInvite(
    String email,
    String normalizedPhone,
  ) {
    final cleanEmail = email.trim().toLowerCase();
    for (final m in _members) {
      final isPending =
          m.status.toLowerCase() == 'invited' ||
          m.status.toLowerCase() == 'pending';
      if (!isPending) continue;

      if (cleanEmail.isNotEmpty && m.email.trim().toLowerCase() == cleanEmail) {
        return m;
      }
      if (normalizedPhone.isNotEmpty) {
        final existingPhone = m.phone.replaceAll(RegExp(r'[\s\-\(\)\.]'), '');
        if (existingPhone.isNotEmpty &&
            existingPhone != '—' &&
            existingPhone == normalizedPhone) {
          return m;
        }
      }
    }
    return null;
  }

  Future<(List<AppRole>, List<StockLocation>)> _loadInvitationOptions(
    String businessId,
  ) => (
    _repository.getRoles(businessId: businessId),
    (widget.locationsRepository ?? LocationRepository()).getLocations(
      businessId: businessId,
      requireFresh: true,
    ),
  ).wait;

  bool get _canInviteToAllLocations =>
      _authorization.isOwner || _authorization.locationScope == 'all';

  bool _canOfferInvitationLocation(StockLocation location, String businessId) =>
      location.businessId == businessId &&
      location.status == 'active' &&
      (_canInviteToAllLocations ||
          _authorization.assignedLocationIds.contains(location.id));

  bool _canOfferInvitationRole(
    AppRole role,
    String businessId,
    Set<String> locationIds,
  ) {
    if (role.businessId != businessId || role.id.isEmpty) return false;
    if (_authorization.isOwner) return true;
    return role.name.toLowerCase() != 'owner' &&
        (_canInviteToAllLocations || role.locationScope == 'selected') &&
        _authorization.permissions.containsAll(role.permissionCodes) &&
        locationIds.containsAll(role.locationIds);
  }

  void _showInviteModal({String? preselectedRole}) {
    if (_teamNeedsRefresh) return;
    final businessId = settingsBusinessId;
    if (businessId == null || !_canManageInvitations) return;
    final scope = _invitationScope;
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    String selectedCountryCode = _getDefaultCountryCode();
    final preferredRole = preselectedRole ?? 'Store Manager';
    String? selectedRoleId;
    String? selectedLocation;
    var options = _loadInvitationOptions(businessId);
    final scopeChanges = Listenable.merge([
      CurrentBusinessService.instance,
      AuthService.instance,
      _authorization,
    ]);

    final countryCodes = [
      {'code': '+91', 'label': '+91 (India)'},
      {'code': '+1', 'label': '+1 (US/CA)'},
      {'code': '+44', 'label': '+44 (UK)'},
      {'code': '+971', 'label': '+971 (UAE)'},
      {'code': '+65', 'label': '+65 (Singapore)'},
      {'code': '+61', 'label': '+61 (Australia)'},
      {'code': '+49', 'label': '+49 (Germany)'},
      {'code': '+33', 'label': '+33 (France)'},
    ];

    String? emailError;
    String? phoneError;
    String? submissionError;
    const unconfirmedCreation =
        'Invitation creation was not confirmed. Refresh Team Directory before trying again.';
    MemberItem? duplicateMember;
    bool isSubmitting = false;
    bool creationUnconfirmed = false;

    Widget buildDialog(
      StateSetter setDialogState,
      AsyncSnapshot<(List<AppRole>, List<StockLocation>)> snapshot,
    ) => ListenableBuilder(
      listenable: scopeChanges,
      builder: (ctx, _) {
        final current = _isCurrentInvitationAction(scope);
        final loading = snapshot.connectionState != ConnectionState.done;
        final data = current && !loading ? snapshot.data : null;
        final locations = [
          for (final location in data?.$2 ?? const <StockLocation>[])
            if (_canOfferInvitationLocation(location, businessId)) location,
        ];
        final locationIds = locations.map((location) => location.id).toSet();
        final roles = [
          for (final role in data?.$1 ?? const <AppRole>[])
            if (_canOfferInvitationRole(role, businessId, locationIds)) role,
        ];
        final role = roles
            .where(
              (role) => selectedRoleId == null
                  ? role.name.toLowerCase() == preferredRole.toLowerCase()
                  : role.id == selectedRoleId,
            )
            .firstOrNull;
        final canSelectAll = data != null && _canInviteToAllLocations;
        final location = selectedLocation ?? (canSelectAll ? '' : null);
        final validLocation = location == ''
            ? canSelectAll
            : locationIds.contains(location);

        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF4EB),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.person_add_alt_1_rounded,
                  color: Color(0xFF92400E),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Invite Team Member',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Full Name (Optional)
                  Text(
                    'Full Name',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'e.g. Alex Morgan',
                      hintStyle: GoogleFonts.inter(
                        color: const Color(0xFF94A3B8),
                        fontSize: 13,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Email Address *
                  Text(
                    'Email Address *',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) {
                      if (emailError != null || duplicateMember != null) {
                        setDialogState(() {
                          emailError = null;
                          duplicateMember = null;
                        });
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'colleague@threadstock.ai',
                      hintStyle: GoogleFonts.inter(
                        color: const Color(0xFF94A3B8),
                        fontSize: 13,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      errorText: emailError,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Mobile Number (Optional, Country Code + Phone Number)
                  Text(
                    'Mobile Number',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Country Code Dropdown
                      Container(
                        width: 140,
                        margin: const EdgeInsets.only(right: 8),
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedCountryCode,
                          isExpanded: true,
                          decoration: InputDecoration(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                          items: countryCodes.map((c) {
                            return DropdownMenuItem<String>(
                              value: c['code'],
                              child: Text(
                                c['label']!,
                                style: GoogleFonts.inter(fontSize: 12.5),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() {
                                selectedCountryCode = val;
                                phoneError = validatePhone(val, phoneCtrl.text);
                              });
                            }
                          },
                        ),
                      ),
                      // Phone Number Input
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          onChanged: (val) {
                            if (phoneError != null || duplicateMember != null) {
                              setDialogState(() {
                                phoneError = null;
                                duplicateMember = null;
                              });
                            }
                          },
                          decoration: InputDecoration(
                            hintText: '98765 43210',
                            hintStyle: GoogleFonts.inter(
                              color: const Color(0xFF94A3B8),
                              fontSize: 13,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            errorText: phoneError,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Role *
                  Text(
                    'Assigned Role *',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!current)
                    const Text('Reopen this form from the current workspace.')
                  else if (loading)
                    const Text('Loading invitation options…')
                  else if (snapshot.hasError) ...[
                    const Text('Could not load invitation options.'),
                    TextButton(
                      onPressed: () => setDialogState(() {
                        options = _loadInvitationOptions(businessId);
                        submissionError = null;
                      }),
                      child: const Text('Retry'),
                    ),
                  ] else if (roles.isEmpty)
                    const Text('No eligible roles are available.')
                  else
                    DropdownButtonFormField<String>(
                      key: ValueKey(('invite-role', role?.id)),
                      initialValue: role?.id,
                      hint: const Text('Select role'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                      items: roles
                          .map(
                            (r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(
                                r.name,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(fontSize: 13),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (val) => setDialogState(() => selectedRoleId = val),
                    ),
                  const SizedBox(height: 14),

                  // Location Access *
                  Text(
                    'Location Access *',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (data != null)
                    DropdownButtonFormField<String>(
                      key: ValueKey((
                        'invite-location',
                        validLocation ? location : null,
                      )),
                      initialValue: validLocation ? location : null,
                      hint: const Text('Select location'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                      items: [
                        if (canSelectAll)
                          const DropdownMenuItem<String>(
                            value: '',
                            child: Text(
                              'All Locations',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ...locations.map(
                          (loc) => DropdownMenuItem<String>(
                            value: loc.id,
                            child: Text(
                              loc.name,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                      onChanged: isSubmitting
                          ? null
                          : (val) =>
                                setDialogState(() => selectedLocation = val),
                    ),
                  if (data != null && !canSelectAll && locations.isEmpty)
                    const Text('No eligible locations are available.'),

                  // Duplicate Invite Banner (if detected)
                  if (submissionError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      submissionError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  if (duplicateMember != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                                color: Color(0xFFB45309),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'An invitation is already pending for this person.',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed:
                                    _getInviteLink(duplicateMember!) == null
                                    ? null
                                    : () => _copyInviteLinkForMember(
                                        duplicateMember!,
                                      ),
                                icon: const Icon(Icons.link_rounded, size: 13),
                                label: const Text('Copy Invite Link'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: Size.zero,
                                  textStyle: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: null,
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 13,
                                ),
                                label: const Text('Resend unavailable'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: Size.zero,
                                  textStyle: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF64748B)),
              ),
            ),
            ElevatedButton(
              onPressed: isSubmitting || creationUnconfirmed || role == null || !validLocation
                  ? null
                  : () async {
                      if (isSubmitting || !_isCurrentInvitationAction(scope))
                        return;
                      final email = emailCtrl.text.trim();
                      final phoneRaw = phoneCtrl.text.trim();

                      // 1. Email validation
                      if (email.isEmpty) {
                        setDialogState(
                          () => emailError = 'Email address is required',
                        );
                        return;
                      }
                      if (!email.contains('@') || email.length < 5) {
                        setDialogState(
                          () =>
                              emailError = 'Please enter a valid email address',
                        );
                        return;
                      }

                      // 2. Phone validation
                      final pErr = validatePhone(selectedCountryCode, phoneRaw);
                      if (pErr != null) {
                        setDialogState(() => phoneError = pErr);
                        return;
                      }

                      final normalizedPhone = normalizePhoneNumber(
                        selectedCountryCode,
                        phoneRaw,
                      );

                      // 3. Duplicate pending check
                      final existing = _findDuplicatePendingInvite(
                        email,
                        normalizedPhone,
                      );
                      if (existing != null) {
                        setDialogState(() => duplicateMember = existing);
                        return;
                      }

                      final requestedLocationId = location == ''
                          ? null
                          : location;
                      setDialogState(() {
                        isSubmitting = true;
                        submissionError = null;
                      });

                      try {
                        final fresh = await _loadInvitationOptions(businessId);
                        if (!ctx.mounted || !_isCurrentInvitationAction(scope))
                          return;
                        final freshLocations = {
                          for (final location in fresh.$2)
                            if (_canOfferInvitationLocation(
                              location,
                              businessId,
                            ))
                              location.id: location,
                        };
                        final confirmedRole = fresh.$1
                            .where(
                              (row) =>
                                  row.id == role.id &&
                                  _canOfferInvitationRole(
                                    row,
                                    businessId,
                                    freshLocations.keys.toSet(),
                                  ),
                            )
                            .firstOrNull;
                        final confirmedLocation =
                            freshLocations[requestedLocationId];
                        if (confirmedRole == null ||
                            (requestedLocationId == null
                                ? !_canInviteToAllLocations
                                : confirmedLocation == null)) {
                          setDialogState(() {
                            options = Future.value(fresh);
                            selectedRoleId = role.id;
                            submissionError =
                                'Invitation options changed. Choose a role and location again.';
                          });
                          return;
                        }
                        final invitation = await _repository
                            .createTeamInvitation(
                              businessId: businessId,
                              email: email,
                              roleId: confirmedRole.id,
                              locationId: requestedLocationId,
                              phone: normalizedPhone,
                            );
                        if (!_isCurrentInvitationAction(scope)) return;
                        _invitationTokens[invitation.id] = invitation.token;
                        if (normalizedPhone.isNotEmpty) {
                          _invitedPhones[email.toLowerCase()] = normalizedPhone;
                        }
                        await _loadRealTeamData();
                        if (ctx.mounted && _isCurrentInvitationAction(scope)) {
                          Navigator.of(ctx).pop();
                          _showInviteSuccessDialog(
                            email: email,
                            role: confirmedRole.name,
                            location:
                                confirmedLocation?.name ?? 'All Locations',
                            phone: normalizedPhone,
                            invitationId: invitation.id,
                            scope: scope,
                          );
                        }
                      } on PostgrestException catch (error) {
                        if (ctx.mounted && _isCurrentInvitationAction(scope)) {
                          setDialogState(() {
                            submissionError = switch (error.code) {
                              '42501' =>
                                'You do not have permission to create this invitation.',
                              '23505' =>
                                'An invitation or membership already exists for this recipient.',
                              _ => unconfirmedCreation,
                            };
                            creationUnconfirmed = submissionError == unconfirmedCreation;
                          });
                          if (creationUnconfirmed) setState(() => _teamNeedsRefresh = true);
                        }
                      } catch (_) {
                        if (ctx.mounted && _isCurrentInvitationAction(scope)) {
                          setDialogState(() {
                            submissionError = unconfirmedCreation;
                            creationUnconfirmed = true;
                          });
                          setState(() => _teamNeedsRefresh = true);
                        }
                      } finally {
                        if (ctx.mounted && _isCurrentInvitationAction(scope)) {
                          setDialogState(() => isSubmitting = false);
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Send Invite'),
            ),
          ],
        );
      },
    );

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => FutureBuilder(
          future: options,
          builder: (context, snapshot) => buildDialog(setDialogState, snapshot),
        ),
      ),
    );
  }

  void _showInviteSuccessDialog({
    required String email,
    required String role,
    required String location,
    required String phone,
    required String invitationId,
    required int scope,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF15803D),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Invitation created',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      email,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      role,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      location,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    if (phone.isNotEmpty && phone != '—') ...[
                      const SizedBox(height: 4),
                      Text(
                        phone,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF334155),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              if (!_isCurrentInvitationAction(scope)) return;
              final token = _invitationTokens[invitationId];
              if (token != null) await _copyInviteLink(_inviteLink(token));
            },
            icon: const Icon(Icons.copy_rounded, size: 14),
            label: const Text('Copy Invite Link'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF181513),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
