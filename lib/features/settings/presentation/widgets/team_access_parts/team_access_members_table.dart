// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../team_access_view.dart';

extension _TeamAccessMembersTable on _TeamAccessViewState {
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
                  onChanged: (_) => _updateState(() {}),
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
      onTap: () => _updateState(() => _selectedFilter = filter),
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
                          _updateState(() {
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
                _updateState(() => _selectedMemberIds.clear());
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

  Widget _buildTableRow(int index, MemberItem item) {
    final memberKey = _getMemberKey(item);
    final isChecked = _selectedMemberIds.contains(memberKey);
    final isFocused = _selectedMemberIndex == index;

    return ThreadStockHoverRow(
      isSelected: isFocused,
      onTap: () {
        // Row click opens Member Details in inspector without changing checkbox
        _updateState(() {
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
                  _updateState(() {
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
}
