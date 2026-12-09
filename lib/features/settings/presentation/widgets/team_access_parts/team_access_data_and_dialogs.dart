// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../team_access_view.dart';

extension _TeamAccessDataAndDialogs on _TeamAccessViewState {
  String? _getInviteLink(MemberItem member) {
    if (!_canManageInvitations || !member.isInvitation) return null;
    final token = _invitationTokens[member.id];
    return token == null ? null : _inviteLink(token);
  }

  Future<void> _loadRealTeamData() async {
    final revision = beginSettingsRead();
    final bizId = settingsBusinessId;
    _updateState(() {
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

      _updateState(() {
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
      _updateState(() {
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

    _updateState(() => _cancellingInvitations = true);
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
        _updateState(() => _cancellingInvitations = false);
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
