// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/network/unconfirmed_write.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../data/team_roles_repository.dart';
import 'settings_read_scope.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class RolesPermissionsView extends StatefulWidget {
  final Function(String title, String subtitle)? onSubNavChanged;
  final ValueChanged<String>? onNavigateToSection;
  final VoidCallback? onInviteMember;

  const RolesPermissionsView({
    super.key,
    this.onSubNavChanged,
    this.onNavigateToSection,
    this.onInviteMember,
    this.repository,
    this.locationsRepository,
  });

  final TeamRolesRepository? repository;
  final LocationRepository? locationsRepository;

  @override
  State<RolesPermissionsView> createState() => _RolesPermissionsViewState();
}

class _RolesPermissionsViewState extends State<RolesPermissionsView>
    with SettingsReadScope<RolesPermissionsView> {
  final TextEditingController _roleSearchController = TextEditingController();
  int _selectedRoleIndex = 0; // Default to Owner
  int _selectedTab =
      0; // 0: Permissions, 1: Users, 2: Locations, 3: Activity Log

  List<AppRole> _roles = [];
  List<TeamMemberRecord> _allMembers = [];
  List<StockLocation> _locations = [];
  List<AuthAuditEvent> _auditEvents = [];

  bool _isLoading = true;
  bool _readFailed = false;
  bool _auditReadFailed = false;
  bool _auditLoading = false;
  bool _directoryAvailable = false;
  int _auditRevision = 0;

  TeamRolesRepository get _repository =>
      widget.repository ?? TeamRolesRepository.instance;
  bool _isSaving = false;
  bool _roleNeedsRefresh = false;

  bool get _canManageRoles =>
      AuthorizationService.instance.isOwner ||
      AuthorizationService.instance.can('settings.manage');
  bool get _canEditDraft => _canManageRoles && !_isSaving && !_roleNeedsRefresh;

  String _roleActionError(Object error) => error is StateError
      ? error.message
      : 'The role change could not be confirmed.';

  // Local draft state for current role
  Set<String> _draftPermissions = {};
  String _draftLocationScope = 'all';
  Set<String> _draftLocationIds = {};
  bool _isDirty = false;

  @override
  void initState() {
    super.initState();
    AuthorizationService.instance.addListener(_authorizationChanged);
    _loadAuthoritativeData();
  }

  void _authorizationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AuthorizationService.instance.removeListener(_authorizationChanged);
    _roleSearchController.dispose();
    super.dispose();
  }

  @override
  void reloadSettingsScope() {
    _roleNeedsRefresh = false;
    _selectedRoleIndex = 0;
    _selectedTab = 0;
    _loadAuthoritativeData();
  }

  Future<void> _loadAuthoritativeData({String? selectRoleId}) async {
    final revision = beginSettingsRead();
    final bizId = settingsBusinessId;
    setState(() {
      _isLoading = bizId != null;
      _isSaving = false;
      _readFailed = false;
      _roles = [];
      _locations = [];
      _allMembers = [];
      _auditEvents = [];
      _directoryAvailable = false;
      _isDirty = false;
      _draftPermissions = {};
      _draftLocationIds = {};
      _auditRevision++;
    });
    if (bizId == null) return;
    try {
      final roles = await _repository.getRoles(businessId: bizId);
      if (!isCurrentSettingsRead(revision)) return;
      final locs = roles.isEmpty && !_canManageRoles
          ? const <StockLocation>[]
          : await (widget.locationsRepository ?? LocationRepository())
                .getLocations(
                  businessId: bizId,
                  onlyActive: false,
                  requireFresh: true,
                );
      List<TeamMemberRecord>? members;
      if (roles.isNotEmpty &&
          AuthorizationService.instance.canAny(const [
            'team.view',
            'team.manage',
          ])) {
        try {
          members = await _repository.getTeamMembers(businessId: bizId);
        } catch (error, stackTrace) {
          // The role itself may be readable even if the directory is unavailable.
          AppLogger.swallowed('RolesPermissionsView', 'Handled exception in LocationRepository', error, stackTrace);
        }
      }
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _roles = roles;
        _allMembers = members ?? [];
        _directoryAvailable = members != null;
        _locations = locs
            .where((location) => location.businessId == bizId)
            .toList();
        final selected = roles.indexWhere((role) => role.id == selectRoleId);
        _selectedRoleIndex = selected < 0 ? 0 : selected;
        _syncDraftFromSelectedRole();
        _isLoading = false;
        _roleNeedsRefresh = false;
      });
      if (_roles.isNotEmpty) unawaited(_loadRoleAuditEvents());
    } catch (_) {
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _isLoading = false;
        _readFailed = true;
      });
    }
  }

  void _syncDraftFromSelectedRole() {
    if (_roles.isEmpty) return;
    final activeRole = _roles[_selectedRoleIndex.clamp(0, _roles.length - 1)];
    _draftPermissions = Set.from(activeRole.permissionCodes);
    _draftLocationScope = activeRole.locationScope;
    _draftLocationIds = Set.from(activeRole.locationIds);
    _isDirty = false;
  }

  Future<void> _loadRoleAuditEvents() async {
    if (_roles.isEmpty || settingsBusinessId == null) return;
    final revision = ++_auditRevision;
    final bizId = settingsBusinessId!;
    final roleId = _currentRole.id;
    setState(() {
      _auditEvents = [];
      _auditReadFailed = false;
      _auditLoading = true;
    });
    try {
      final events = await _repository.getAuditEvents(
        businessId: bizId,
        roleId: roleId,
      );
      if (!mounted || revision != _auditRevision || settingsBusinessId != bizId)
        return;
      setState(() {
        _auditEvents = events;
        _auditLoading = false;
      });
    } catch (_) {
      if (!mounted || revision != _auditRevision || settingsBusinessId != bizId)
        return;
      setState(() {
        _auditReadFailed = true;
        _auditLoading = false;
      });
    }
  }

  AppRole get _currentRole => _roles[_selectedRoleIndex];

  List<AppRole> get _filteredRoles {
    final q = _roleSearchController.text.trim().toLowerCase();
    if (q.isEmpty) return _roles;
    return _roles
        .where(
          (r) =>
              r.name.toLowerCase().contains(q) ||
              r.description.toLowerCase().contains(q),
        )
        .toList();
  }

  List<TeamMemberRecord> get _membersForCurrentRole {
    final r = _currentRole;
    return _allMembers.where((m) => m.roleId == r.id).toList();
  }

  Future<void> _handleSaveChanges() async {
    final bizId = settingsBusinessId;
    if (bizId == null ||
        _roles.isEmpty ||
        !_isDirty ||
        !_canEditDraft ||
        _currentRole.name.toLowerCase() == 'owner') {
      return;
    }
    final roleId = _currentRole.id;
    final revision = beginSettingsRead();

    setState(() => _isSaving = true);
    try {
      await _repository.updateRolePermissions(
        roleId: roleId,
        businessId: bizId,
        permissionCodes: _draftPermissions,
        locationScope: _draftLocationScope,
        locationIds: _draftLocationIds.toList(),
        isCurrentRequest: () =>
            isCurrentSettingsRead(revision) && _canManageRoles,
      );
      if (!mounted || !isCurrentSettingsRead(revision)) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Changes saved.')));
      await AuthorizationService.instance.refreshAuthorization(
        businessId: bizId,
        forceRefresh: true,
      );
      if (isCurrentSettingsRead(revision)) {
        await _loadAuthoritativeData(selectRoleId: roleId);
      }
    } catch (error) {
      if (!mounted || !isCurrentSettingsRead(revision)) return;
      if (error is UnconfirmedWrite) setState(() => _roleNeedsRefresh = true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_roleActionError(error))));
    } finally {
      if (isCurrentSettingsRead(revision)) setState(() => _isSaving = false);
    }
  }

  Future<void> _handleDeleteRole(AppRole role) async {
    final bizId = settingsBusinessId;
    if (bizId == null ||
        !_canEditDraft ||
        role.isSystem ||
        role.businessId != bizId)
      return;
    final revision = beginSettingsRead();
    setState(() => _isSaving = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Delete Role: ${role.name}?',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: Text(
            'Are you sure you want to delete this custom role? This action cannot be undone.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF4B5563),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              child: const Text('Delete Role'),
            ),
          ],
        ),
      );

      if (confirmed != true ||
          !isCurrentSettingsRead(revision) ||
          !_canManageRoles) {
        return;
      }
      await _repository.deleteCustomRole(
        role.id,
        businessId: bizId,
        isCurrentRequest: () =>
            isCurrentSettingsRead(revision) && _canManageRoles,
      );
      if (!mounted || !isCurrentSettingsRead(revision)) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Role "${role.name}" deleted.')));
      await _loadAuthoritativeData();
    } catch (error) {
      if (!mounted || !isCurrentSettingsRead(revision)) return;
      if (error is UnconfirmedWrite) setState(() => _roleNeedsRefresh = true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_roleActionError(error))));
    } finally {
      if (isCurrentSettingsRead(revision)) setState(() => _isSaving = false);
    }
  }

  Future<void> _showCreateRoleModal() async {
    final bizId = settingsBusinessId;
    if (bizId == null || !_canEditDraft) return;
    final revision = beginSettingsRead();
    final locations = List<StockLocation>.of(_locations);
    String enteredName = '';
    String enteredDescription = '';
    final selectedCodes = <String>{};
    String locationScope = 'all';
    final selectedLocIds = <String>{};
    String? errorMessage;
    bool submitting = false;

    final created = await showDialog<AppRole>(
      barrierDismissible: false,
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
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
                    Icons.admin_panel_settings_outlined,
                    color: Color(0xFF92400E),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Create Custom Access Role',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (errorMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFEE2E2)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: Color(0xFFDC2626),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                errorMessage!,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFFB91C1C),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    // Step 1: Details
                    Text(
                      'ROLE DETAILS',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      enabled: !submitting,
                      onChanged: (value) => enteredName = value,
                      decoration: InputDecoration(
                        labelText: 'Role Name *',
                        hintText: 'e.g. Warehouse Manager',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      enabled: !submitting,
                      onChanged: (value) => enteredDescription = value,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Description',
                        hintText: 'Describe responsibilities and access...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Step 2: Location Scope
                    Text(
                      'LOCATION SCOPE',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 16,
                      children: [
                        for (final (scope, label) in const [
                          ('all', 'All Locations'),
                          ('selected', 'Selected Locations'),
                        ])
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Radio<String>(
                                value: scope,
                                groupValue: locationScope,
                                onChanged: submitting
                                    ? null
                                    : (_) => setModalState(
                                        () => locationScope = scope,
                                      ),
                                activeColor: const Color(0xFFB45309),
                              ),
                              Text(label),
                            ],
                          ),
                      ],
                    ),
                    if (locationScope == 'selected') ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: locations.map((loc) {
                          final isSelected = selectedLocIds.contains(loc.id);
                          return FilterChip(
                            label: Text(loc.name),
                            selected: isSelected,
                            onSelected: submitting
                                ? null
                                : (val) {
                                    setModalState(() {
                                      if (val) {
                                        selectedLocIds.add(loc.id);
                                      } else {
                                        selectedLocIds.remove(loc.id);
                                      }
                                    });
                                  },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Step 3: Permissions Catalog
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'ASSIGN PERMISSIONS (${selectedCodes.length}/${AppPermission.catalog.length})',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        TextButton(
                          onPressed: submitting
                              ? null
                              : () {
                                  setModalState(() {
                                    if (selectedCodes.length ==
                                        AppPermission.catalog.length) {
                                      selectedCodes.clear();
                                    } else {
                                      selectedCodes.addAll(
                                        AppPermission.catalog.map(
                                          (p) => p.code,
                                        ),
                                      );
                                    }
                                  });
                                },
                          child: Text(
                            selectedCodes.length == AppPermission.catalog.length
                                ? 'Deselect All'
                                : 'Select All',
                            style: GoogleFonts.inter(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 220,
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: AppPermission.catalog.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: Color(0xFFF1F5F9)),
                        itemBuilder: (context, idx) {
                          final perm = AppPermission.catalog[idx];
                          final isChecked = selectedCodes.contains(perm.code);
                          return CheckboxListTile(
                            dense: true,
                            value: isChecked,
                            title: Text(
                              perm.name,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${perm.module} • ${perm.code}',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            onChanged: submitting
                                ? null
                                : (val) {
                                    setModalState(() {
                                      if (val == true) {
                                        selectedCodes.add(perm.code);
                                      } else {
                                        selectedCodes.remove(perm.code);
                                      }
                                    });
                                  },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: const Color(0xFF64748B)),
                ),
              ),
              ElevatedButton(
                onPressed: submitting || _roleNeedsRefresh
                    ? null
                    : () async {
                        if (!isCurrentSettingsRead(revision) ||
                            !_canManageRoles) {
                          setModalState(
                            () => errorMessage =
                                'The workspace or access changed. Close this dialog and try again.',
                          );
                          return;
                        }
                        final name = enteredName.trim();
                        if (name.length < 2) {
                          setModalState(
                            () => errorMessage =
                                'Role name must be at least 2 characters.',
                          );
                          return;
                        }

                        // Normalized uniqueness check
                        if (_roles.any(
                          (r) =>
                              r.name.trim().toLowerCase() == name.toLowerCase(),
                        )) {
                          setModalState(
                            () => errorMessage =
                                'A role named "$name" already exists.',
                          );
                          return;
                        }

                        setModalState(() {
                          submitting = true;
                          errorMessage = null;
                        });
                        try {
                          final role = await _repository.createCustomRole(
                            businessId: bizId,
                            name: name,
                            description: enteredDescription.trim(),
                            permissionCodes: selectedCodes,
                            locationScope: locationScope,
                            locationIds: selectedLocIds.toList(),
                            isCurrentRequest: () =>
                                ctx.mounted &&
                                isCurrentSettingsRead(revision) &&
                                _canManageRoles,
                          );
                          if (!ctx.mounted || !isCurrentSettingsRead(revision))
                            return;
                          Navigator.of(ctx).pop(role);
                        } catch (error) {
                          if (ctx.mounted) {
                            if (error is UnconfirmedWrite &&
                                isCurrentSettingsRead(revision)) {
                              setState(() => _roleNeedsRefresh = true);
                            }
                            setModalState(() {
                              errorMessage = isCurrentSettingsRead(revision)
                                  ? _roleActionError(error)
                                  : 'The workspace changed. Close this dialog and reload the role list.';
                            });
                          }
                        } finally {
                          if (ctx.mounted)
                            setModalState(() => submitting = false);
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(submitting ? 'Creating…' : 'Create Role'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || created == null || !isCurrentSettingsRead(revision)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Custom role "${created.name}" created.')),
    );
    await _loadAuthoritativeData(selectRoleId: created.id);
  }

  Widget _roleReadback() => Row(
    children: [
      const Expanded(child: Text('The last role change was not confirmed.')),
      TextButton(
        onPressed: () => _loadAuthoritativeData(
          selectRoleId: _roles.isEmpty ? null : _currentRole.id,
        ),
        child: const Text('Refresh roles'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_readFailed || settingsBusinessId == null || _roles.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSubNavTabs(),
            const SizedBox(height: 24),
            if (_readFailed) ...[
              const Text('Could not load roles and location assignments.'),
              TextButton(
                onPressed: _loadAuthoritativeData,
                child: const Text('Retry'),
              ),
            ] else if (settingsBusinessId == null)
              const Text('Select a business to view Roles & Permissions.')
            else ...[
              const Text('No roles saved for this business.'),
              if (_roleNeedsRefresh) _roleReadback(),
              if (_canManageRoles)
                OutlinedButton(
                  onPressed: _canEditDraft ? _showCreateRoleModal : null,
                  child: const Text('Create Role'),
                ),
            ],
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sub-Navigation Tabs Row (Team, Roles & Permissions, Locations)
          _buildSubNavTabs(),
          const SizedBox(height: 20),
          if (_roleNeedsRefresh) _roleReadback(),

          // Main Layout
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 1060;
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 290, child: _buildRolesListColumn()),
                    const SizedBox(width: 20),
                    Expanded(child: _buildRoleDetailColumn()),
                  ],
                );
              }
              return Column(
                children: [
                  _buildRolesListColumn(),
                  const SizedBox(height: 20),
                  _buildRoleDetailColumn(),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          _buildBestPracticesBanner(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // Sub-Navigation Tabs
  Widget _buildSubNavTabs() {
    final tabs = [
      {'title': 'Team', 'id': 'team_directory'},
      {'title': 'Roles & Permissions', 'id': 'roles_permissions'},
      {'title': 'Locations', 'id': 'locations'},
    ];

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            InkWell(
              onTap: () {
                final sec = tabs[i]['id']!;
                widget.onNavigateToSection?.call(sec);
              },
              child: Container(
                padding: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: tabs[i]['id'] == 'roles_permissions'
                          ? const Color(0xFFD97706)
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  tabs[i]['title']!,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: tabs[i]['id'] == 'roles_permissions'
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: tabs[i]['id'] == 'roles_permissions'
                        ? const Color(0xFF181513)
                        : const Color(0xFF6B7280),
                  ),
                ),
              ),
            ),
            if (i < tabs.length - 1) const SizedBox(width: 26),
          ],
        ],
      ),
    );
  }

  // Left Column: Roles List
  Widget _buildRolesListColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ThreadStock Access Roles',
          style: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Manage roles and control permissions across your organization.',
          style: GoogleFonts.inter(
            fontSize: 12,
            color: const Color(0xFF6B7280),
            height: 1.3,
          ),
        ),
        const SizedBox(height: 14),

        // [+ Create Role] Button
        if (_canManageRoles) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _canEditDraft ? _showCreateRoleModal : null,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Create Role'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB45309),
                side: const BorderSide(color: Color(0xFFFDE68A)),
                backgroundColor: const Color(0xFFFFFBEB).withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10),
                textStyle: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Search Input
        Container(
          height: 38,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFD1D5DB)),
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
                  controller: _roleSearchController,
                  style: GoogleFonts.inter(fontSize: 12.5),
                  decoration: const InputDecoration(
                    hintText: 'Search roles...',
                    hintStyle: TextStyle(
                      color: Color(0xFF9CA3AF),
                      fontSize: 12.5,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Roles Tiles List
        for (int i = 0; i < _filteredRoles.length; i++) ...[
          _buildRoleTile(_filteredRoles[i], i),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildRoleTile(AppRole role, int index) {
    final isSelected = _currentRole.id == role.id;

    IconData roleIcon = Icons.badge_outlined;
    if (role.name == 'Owner') {
      roleIcon = Icons.workspace_premium_outlined;
    } else if (role.name == 'Store Manager') {
      roleIcon = Icons.storefront_outlined;
    } else if (role.name == 'Cashier') {
      roleIcon = Icons.point_of_sale_outlined;
    } else if (role.name == 'Inventory Staff') {
      roleIcon = Icons.inventory_2_outlined;
    }

    return InkWell(
      onTap: () {
        if (_isSaving) return;
        final realIdx = _roles.indexWhere((r) => r.id == role.id);
        setState(() {
          _selectedRoleIndex = realIdx != -1 ? realIdx : index;
          _syncDraftFromSelectedRole();
        });
        _loadRoleAuditEvents();
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFFFFBEB) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFD97706)
                : const Color(0xFFE5E7EB),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              roleIcon,
              size: 18,
              color: isSelected
                  ? const Color(0xFFD97706)
                  : const Color(0xFF6B7280),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    role.name,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  if (role.description.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      role.description,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF6B7280),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (_directoryAvailable && role.memberCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${role.memberCount} assigned',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Right Column: Role Detail
  Widget _buildRoleDetailColumn() {
    final activeRole = _currentRole;
    final isOwner = activeRole.name.toLowerCase() == 'owner';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${activeRole.name} Access Profile',
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (activeRole.isSystem) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'System Role',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isOwner
                        ? 'Full business administration authority'
                        : activeRole.description,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                if (!isOwner) ...[
                  ElevatedButton(
                    onPressed: _isDirty && _canEditDraft
                        ? _handleSaveChanges
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF181513),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFE2E8F0),
                      disabledForegroundColor: const Color(0xFF94A3B8),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      textStyle: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: _isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save Changes'),
                  ),
                  if (!activeRole.isSystem && _canManageRoles) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFDC2626),
                      ),
                      tooltip: 'Delete Custom Role',
                      onPressed: _canEditDraft
                          ? () => _handleDeleteRole(activeRole)
                          : null,
                    ),
                  ],
                ] else ...[
                  ThreadStockTooltip.disabled(
                    title: 'Owner Permissions Locked',
                    reason: 'Owners always have full business access.',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: Color(0xFFB45309),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Permissions Locked',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFB45309),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Tabs Row (Permissions, Users, Locations, Activity Log)
        _buildTabsRow(),
        const SizedBox(height: 16),

        // Tab Content
        if (_selectedTab == 0) ...[
          _buildPermissionsCard(isOwner),
          const SizedBox(height: 16),
          _buildRoleInfoCard(activeRole),
        ] else if (_selectedTab == 1) ...[
          _buildRoleUsersCard(activeRole),
        ] else if (_selectedTab == 2) ...[
          _buildRoleLocationsCard(activeRole, isOwner),
        ] else if (_selectedTab == 3) ...[
          _buildRoleActivityCard(activeRole),
        ],
      ],
    );
  }

  Widget _buildTabsRow() {
    final tabs = ['Permissions', 'Users', 'Locations', 'Activity Log'];
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            InkWell(
              onTap: () => setState(() => _selectedTab = i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _selectedTab == i
                          ? const Color(0xFFB45309)
                          : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                ),
                child: Text(
                  tabs[i],
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: _selectedTab == i
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: _selectedTab == i
                        ? const Color(0xFF92400E)
                        : const Color(0xFF6B7280),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }

  // Permissions Card: Real 21 permissions grouped by module
  Widget _buildPermissionsCard(bool isOwner) {
    final modules = <String, List<AppPermission>>{};
    for (final perm in AppPermission.catalog) {
      modules.putIfAbsent(perm.module, () => []).add(perm);
    }

    final grantedCount = isOwner
        ? AppPermission.catalog.length
        : _draftPermissions.length;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Access Permissions ($grantedCount / ${AppPermission.catalog.length})',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
                if (!isOwner && _canEditDraft)
                  Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _draftPermissions.addAll(
                              AppPermission.catalog.map((p) => p.code),
                            );
                            _isDirty = true;
                          });
                        },
                        child: const Text('Grant All'),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _draftPermissions.clear();
                            _isDirty = true;
                          });
                        },
                        child: const Text('Revoke All'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),

          for (final entry in modules.entries) ...[
            Container(
              color: const Color(0xFFF8FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text(
                    entry.key.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF475569),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
            for (final perm in entry.value) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            perm.name,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                          Text(
                            perm.description.isNotEmpty
                                ? perm.description
                                : perm.code,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isOwner)
                      ThreadStockTooltip.disabled(
                        title: 'Owner Permission Locked',
                        reason: 'Owners always have full business access.',
                        child: const Switch(
                          value: true,
                          onChanged: null, // Locked / read-only for Owner
                          activeColor: Color(0xFFB45309),
                        ),
                      )
                    else
                      Switch(
                        value: _draftPermissions.contains(perm.code),
                        activeColor: const Color(0xFFB45309),
                        onChanged: !_canEditDraft
                            ? null
                            : (val) {
                                setState(() {
                                  if (val) {
                                    _draftPermissions.add(perm.code);
                                  } else {
                                    _draftPermissions.remove(perm.code);
                                  }
                                  _isDirty = true;
                                });
                              },
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],
          ],
        ],
      ),
    );
  }

  // Users Tab: Honest real assigned users
  Widget _buildRoleUsersCard(AppRole role) {
    if (!_directoryAvailable)
      return const Text('Member assignments unavailable.');
    final users = _membersForCurrentRole;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Assigned Members (${users.length})',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  widget.onInviteMember?.call();
                },
                icon: const Icon(Icons.person_add_outlined, size: 14),
                label: const Text('Invite Member'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (users.isEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.person_outline_rounded,
                      size: 28,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No users assigned to ${role.name}',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Assign an existing team member or invite someone new.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: widget.onInviteMember,
                    icon: const Icon(Icons.mail_outline_rounded, size: 14),
                    label: const Text('Invite Member'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      side: const BorderSide(color: Color(0xFFFDE68A)),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            for (final u in users) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: const Color(0xFFEFF6FF),
                      child: Text(
                        u.fullName.isNotEmpty
                            ? u.fullName[0].toUpperCase()
                            : 'U',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF2563EB),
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
                              Text(
                                u.fullName,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF111827),
                                ),
                              ),
                              if (u.isCurrentUser) ...[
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
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF2563EB),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            u.email.isNotEmpty ? u.email : 'No email',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: u.status == 'Active'
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        u.status,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: u.status == 'Active'
                              ? const Color(0xFF15803D)
                              : const Color(0xFFD97706),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],
          ],
        ],
      ),
    );
  }

  // Locations Tab: Location Scope
  Widget _buildRoleLocationsCard(AppRole role, bool isOwner) {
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
          Row(
            children: [
              const Icon(
                Icons.storefront_outlined,
                size: 20,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 10),
              Text(
                'Location Access Scope (${role.name})',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isOwner
                ? 'Owner authority applies across all active and future business locations.'
                : 'Choose whether members with the ${role.name} role operate across all locations or only selected stores.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 16),

          if (isOwner) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: Color(0xFF15803D),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'All Locations (Active across all storefronts & warehouses)',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Row(
              children: [
                Radio<String>(
                  value: 'all',
                  groupValue: _draftLocationScope,
                  onChanged: !_canEditDraft
                      ? null
                      : (v) {
                          setState(() {
                            _draftLocationScope = v ?? 'all';
                            _isDirty = true;
                          });
                        },
                  activeColor: const Color(0xFFB45309),
                ),
                const Text('All Locations'),
                const SizedBox(width: 20),
                Radio<String>(
                  value: 'selected',
                  groupValue: _draftLocationScope,
                  onChanged: !_canEditDraft
                      ? null
                      : (v) {
                          setState(() {
                            _draftLocationScope = v ?? 'selected';
                            _isDirty = true;
                          });
                        },
                  activeColor: const Color(0xFFB45309),
                ),
                const Text('Selected Locations'),
              ],
            ),
            if (_draftLocationScope == 'selected') ...[
              const SizedBox(height: 12),
              if (_locations.isEmpty)
                Text(
                  'No physical locations configured yet.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF94A3B8),
                  ),
                )
              else
                Column(
                  children: _locations.map((loc) {
                    final isChecked = _draftLocationIds.contains(loc.id);
                    return Material(
                      color: Colors.transparent,
                      child: CheckboxListTile(
                        dense: true,
                        value: isChecked,
                        title: Text(
                          loc.name,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${loc.locationType} • ${loc.city ?? "Regional"}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                        onChanged: !_canEditDraft
                            ? null
                            : (val) {
                                setState(() {
                                  if (val == true) {
                                    _draftLocationIds.add(loc.id);
                                  } else {
                                    _draftLocationIds.remove(loc.id);
                                  }
                                  _isDirty = true;
                                });
                              },
                      ),
                    );
                  }).toList(),
                ),
            ],
          ],
        ],
      ),
    );
  }

  // Activity Log Tab: Real Audit History
  Widget _buildRoleActivityCard(AppRole role) {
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
          Row(
            children: [
              const Icon(
                Icons.history_rounded,
                size: 20,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 10),
              Text(
                'Role Activity & Audit Log (${role.name})',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (_auditLoading)
            const CircularProgressIndicator()
          else if (_auditReadFailed)
            const Text('Could not load role activity.')
          else if (_auditEvents.isEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 28),
              alignment: Alignment.center,
              child: Column(
                children: [
                  const Icon(
                    Icons.history_toggle_off_rounded,
                    size: 28,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No role changes recorded yet.',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            for (final ev in _auditEvents) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFEF3C7),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.edit_outlined,
                        size: 13,
                        color: Color(0xFFB45309),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${ev.actorName} • ${ev.eventType}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            DateFormat(
                              'MMM d, yyyy h:mm a',
                            ).format(ev.createdAt),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],
          ],
        ],
      ),
    );
  }

  // Real Role Info Card (no fake 2027 future dates or Typical Users)
  Widget _buildRoleInfoCard(AppRole role) {
    final createdStr = role.createdAt != null
        ? DateFormat('MMM d, yyyy').format(role.createdAt!)
        : 'Platform Default';
    final updatedStr = role.updatedAt != null
        ? DateFormat('MMM d, yyyy').format(role.updatedAt!)
        : (role.createdAt != null
              ? DateFormat('MMM d, yyyy').format(role.createdAt!)
              : 'Synchronized');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Role Information',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 12),
          _buildInfoRow('Role Type', role.isSystem ? 'System' : 'Custom'),
          _buildInfoRow(
            'Location Scope',
            role.locationScope == 'all'
                ? 'All Locations'
                : 'Selected Locations',
          ),
          _buildInfoRow('Created', createdStr),
          _buildInfoRow('Last Updated', updatedStr),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B7280),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBestPracticesBanner() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Color(0xFFFBF4EB),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              color: Color(0xFFD97706),
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Permission Best Practices',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Review and restrict access based on the principle of least privilege. Keep your data and operations secure.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
