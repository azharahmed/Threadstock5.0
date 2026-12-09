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

part 'team_access_parts/team_access_models.dart';
part 'team_access_parts/team_access_data_and_dialogs.dart';
part 'team_access_parts/team_access_members_table.dart';
part 'team_access_parts/team_access_member_details.dart';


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
  void _updateState(VoidCallback fn) => setState(fn);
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

}
