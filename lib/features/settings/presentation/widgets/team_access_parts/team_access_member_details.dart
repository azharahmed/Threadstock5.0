// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../team_access_view.dart';

extension _TeamAccessMemberDetails on _TeamAccessViewState {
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
      _updateState(() {});
    }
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
        _updateState(() => _activeSubNavIndex = index);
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

  void _showInvitationFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFF181513),
        duration: const Duration(seconds: 3),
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
}
