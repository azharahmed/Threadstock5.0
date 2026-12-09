// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/threadstock_typography.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/network/unconfirmed_write.dart';
import '../../../../core/responsive/desktop_layout.dart';

import '../../../inventory/data/location_repository.dart';
import '../../data/team_roles_repository.dart';
import 'add_location_view.dart';
import 'settings_read_scope.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class LocationNodeData {
  final String id;
  final String name;
  final bool isPrimary;
  final String type;
  final String cityRegion;
  final String inventory;
  final String staff;
  final String status;
  final String code;
  final String currency;
  final String taxClass;
  final String fullAddress;
  final String timezone;
  final String description;
  final String imagePath;
  final int? totalSkus;
  final int? staffMembers;
  final String? managerName;
  final List<String> activeRoles;
  final List<String> teamMemberNames;
  final List<String> permissions;

  const LocationNodeData({
    required this.id,
    required this.name,
    required this.isPrimary,
    required this.type,
    required this.cityRegion,
    required this.inventory,
    required this.staff,
    required this.status,
    required this.code,
    required this.currency,
    required this.taxClass,
    required this.fullAddress,
    required this.timezone,
    required this.description,
    required this.imagePath,
    required this.totalSkus,
    required this.staffMembers,
    this.managerName,
    this.activeRoles = const [],
    this.teamMemberNames = const [],
    required this.permissions,
  });
}

class LocationsView extends StatefulWidget {
  const LocationsView({
    super.key,
    this.onAddLocation,
    this.onNavigateToSection,
    this.repository,
  });

  final VoidCallback? onAddLocation;
  final ValueChanged<String>? onNavigateToSection;
  final LocationRepository? repository;

  @override
  State<LocationsView> createState() => _LocationsViewState();
}

class _LocationsViewState extends State<LocationsView>
    with SettingsReadScope<LocationsView> {
  List<LocationNodeData> _nodes = const [];
  String? _selectedNodeId;
  bool _isLoading = true;
  bool _readFailed = false;
  bool _isChangingStatus = false;
  String? _statusError;
  bool _statusNeedsRefresh = false;
  late final _repository = widget.repository ?? LocationRepository();
  final _authorization = AuthorizationService.instance;

  bool get _canManage => _authorization.can('settings.manage');

  @override
  void initState() {
    super.initState();
    _loadLocations();
  }

  @override
  void reloadSettingsScope() {
    _statusNeedsRefresh = false;
    _loadLocations();
  }

  Future<void> _loadLocations({String? preferredNodeId}) async {
    final revision = beginSettingsRead();
    final bizId = settingsBusinessId;
    setState(() {
      _nodes = [];
      _selectedNodeId = null;
      _isLoading = bizId != null;
      _readFailed = false;
      _isChangingStatus = false;
      _statusError = null;
    });
    if (bizId == null) return;
    try {
      final locs = await _repository.getLocations(
        businessId: bizId,
        onlyActive: false,
        requireFresh: true,
      );
      if (!isCurrentSettingsRead(revision)) return;
      List<TeamMemberRecord>? members;
      if (AuthorizationService.instance.canAny(const [
        'team.view',
        'team.manage',
      ])) {
        try {
          members = await TeamRolesRepository.instance.getTeamMembers(
            businessId: bizId,
          );
        } catch (error, stackTrace) {
          // The location directory remains readable even if staff details are unavailable.
          AppLogger.swallowed('LocationsView', 'Handled exception in _loadLocations', error, stackTrace);
        }
      }
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _nodes = [
          for (final l in locs)
            if (l.businessId == bizId)
              (() {
                final address = [l.streetAddress, l.city, l.postalCode]
                    .whereType<String>()
                    .where((piece) => piece.isNotEmpty)
                    .join(', ');
                final assigned = members
                    ?.where(
                      (m) =>
                          m.locationId == l.id &&
                          m.status.toLowerCase() == 'active',
                    )
                    .toList();
                final timezone = l.timezone?.trim();
                return LocationNodeData(
                  id: l.id,
                  name: l.name,
                  isPrimary: false,
                  type: l.locationType,
                  cityRegion: l.city ?? 'Unavailable',
                  inventory: 'Unavailable',
                  staff: assigned == null
                      ? 'Unavailable'
                      : '${assigned.length} assigned',
                  status: l.status,
                  code: 'Unavailable',
                  currency: 'Unavailable',
                  taxClass: 'Unavailable',
                  fullAddress: address.isEmpty
                      ? 'Address not specified'
                      : address,
                  timezone: timezone == null || timezone.isEmpty
                      ? 'Not configured'
                      : timezone,
                  description: 'Workspace location',
                  imagePath: '',
                  totalSkus: null,
                  staffMembers: assigned?.length,
                  activeRoles:
                      assigned?.map((m) => m.roleName).toSet().toList() ?? [],
                  teamMemberNames:
                      assigned?.map((m) => m.fullName).toList() ?? [],
                  permissions: const [],
                );
              })(),
        ];
        _selectedNodeId = _nodes.any((node) => node.id == preferredNodeId)
            ? preferredNodeId
            : _nodes.firstOrNull?.id;
        _statusNeedsRefresh = false;
        _isLoading = false;
      });
    } catch (_) {
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _isLoading = false;
        _readFailed = true;
      });
    }
  }

  Future<void> _showAddLocationDialog() async {
    if (!_canManage || _isChangingStatus) return;
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        child: SizedBox(
          width: 720,
          height: 640,
          child: AddLocationView(
            repository: _repository,
            onCancel: () => Navigator.of(dialogContext).pop(false),
            onCreated: (_) => Navigator.of(dialogContext).pop(true),
          ),
        ),
      ),
    );
    if (created == true && mounted) {
      await _loadLocations();
    }
  }

  Future<void> _changeStatus(LocationNodeData node) async {
    final businessId = settingsBusinessId;
    if (!_canManage || _isChangingStatus || _statusNeedsRefresh || businessId == null) return;
    final deactivating = node.status == 'active';
    final action = deactivating ? 'Deactivate' : 'Reactivate';
    final revision = beginSettingsRead();
    setState(() {
      _isChangingStatus = true;
      _statusError = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('$action location?'),
          content: Text(
            deactivating
                ? 'Deactivate "${node.name}" and remove it from active location lists?'
                : 'Reactivate "${node.name}" and return it to active location lists?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(action),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !isCurrentSettingsRead(revision) ||
          !_canManage) {
        return;
      }
      final location = await _repository.changeConfirmedLocationStatus(
        businessId: businessId,
        locationId: node.id,
        previousStatus: node.status,
        isCurrentRequest: () => isCurrentSettingsRead(revision) && _canManage,
      );
      if (!mounted || !isCurrentSettingsRead(revision) || !_canManage) return;
      final result = location.status == 'inactive'
          ? 'deactivated'
          : 'reactivated';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Location "${location.name}" $result.')),
      );
      await _loadLocations(preferredNodeId: node.id);
    } catch (e) {
      if (isCurrentSettingsRead(revision) && _canManage) {
        setState(() {
          _statusError = e is StateError
              ? e.message
              : LocationRepository.unconfirmedLocationWrite;
          _statusNeedsRefresh = e is UnconfirmedWrite || e is! StateError;
        });
      }
    } finally {
      if (isCurrentSettingsRead(revision)) {
        setState(() => _isChangingStatus = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _authorization,
    builder: (context, _) => _buildLocations(),
  );

  Widget _buildLocations() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_readFailed || settingsBusinessId == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _readFailed
                  ? 'Could not load locations.'
                  : 'Select a business to view locations.',
            ),
            if (_readFailed)
              TextButton(onPressed: _loadLocations, child: const Text('Retry')),
          ],
        ),
      );
    }

    if (_nodes.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 48),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.storefront_outlined,
                      size: 48,
                      color: Color(0xFF9E958A),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No operational nodes configured',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Add a store, warehouse, or distribution facility to begin tracking inventory allocations.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF7A7268),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final selectedNode = _nodes.firstWhere(
      (n) => n.id == _selectedNodeId,
      orElse: () => _nodes.first,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 20,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.onNavigateToSection != null) ...[
                _buildTopTabs(),
                const SizedBox(height: 20),
              ],
              // Header Row: Operational Nodes + SYSTEM NODES pill + [+ Add Location]
              _buildHeader(),
              const SizedBox(height: 24),

              // Two-Column Layout: Left Nodes Table + Right Selected Node Detail Card
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Table Area
                  Expanded(flex: 14, child: _buildNodesTableCard()),
                  const SizedBox(width: 24),

                  // Right Detail Card
                  Expanded(flex: 9, child: _buildNodeDetailPanel(selectedNode)),
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopTabs() {
    final tabs = ['Team', 'Roles & Permissions', 'Locations'];
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            InkWell(
              onTap: () {
                if (i == 0) {
                  widget.onNavigateToSection?.call('team_directory');
                } else if (i == 1) {
                  widget.onNavigateToSection?.call('roles_permissions');
                }
              },
              child: Container(
                padding: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: i == 2
                          ? const Color(0xFFD97706)
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  tabs[i],
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: i == 2 ? FontWeight.w700 : FontWeight.w500,
                    color: i == 2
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

  // ========================================================
  // HEADER ROW
  // ========================================================
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Title & System Nodes Badge & Subtitle
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    'Operational Nodes',
                    style: ThreadStockTypography.pageTitle(context),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF1F9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFD4E3F3)),
                    ),
                    child: Text(
                      '${_nodes.length} SYSTEM NODE${_nodes.length == 1 ? '' : 'S'}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: const Color(0xFF2F669A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Manage your stores, warehouses, and distribution locations.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6E665B),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),

        // [+ Add Location] Button — requires settings.manage
        if (_canManage)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _isChangingStatus
                  ? null
                  : widget.onAddLocation ?? _showAddLocationDialog,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF382718),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E1C1A).withOpacity(0.12),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.add, size: 17, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(
                      'Add Location',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ========================================================
  // LEFT: OPERATIONAL NODES TABLE
  // ========================================================
  Widget _buildNodesTableCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEBE2D5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidget = Column(
            children: [
              // Table Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFEBE2D5), width: 1.0),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 7,
                      child: Text(
                        'Location Name',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Type',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'City / Region',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Inventory',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Staff',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Status',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A7268),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                  ],
                ),
              ),

              // Table Rows
              ...List.generate(_nodes.length, (index) {
                final node = _nodes[index];
                final isSelected = node.id == _selectedNodeId;
                final isLast = index == _nodes.length - 1;

                return InkWell(
                  onTap: _isChangingStatus
                      ? null
                      : () => setState(() {
                          _selectedNodeId = node.id;
                          if (!_statusNeedsRefresh) _statusError = null;
                        }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFFF9EE)
                          : Colors.white,
                      border: Border(
                        bottom: isLast
                            ? BorderSide.none
                            : const BorderSide(
                                color: Color(0xFFF1EAE0),
                                width: 1.0,
                              ),
                        left: isSelected
                            ? const BorderSide(
                                color: Color(0xFFBA8A55),
                                width: 3.0,
                              )
                            : BorderSide.none,
                      ),
                    ),
                    child: Row(
                      children: [
                        // Location Name + Icon + (Primary badge)
                        Expanded(
                          flex: 7,
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFFF6EBDD)
                                      : const Color(0xFFF5F2EC),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  node.isPrimary
                                      ? Icons.storefront_outlined
                                      : (node.type.contains('Warehouse') ||
                                                node.type.contains('Storage')
                                            ? Icons.home_work_outlined
                                            : Icons
                                                  .store_mall_directory_outlined),
                                  size: 17,
                                  color: isSelected
                                      ? const Color(0xFFBA8A55)
                                      : const Color(0xFF7A7268),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            node.name,
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                            style: GoogleFonts.inter(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF181513),
                                            ),
                                          ),
                                        ),
                                        if (node.isPrimary) ...[
                                          const SizedBox(width: 4),
                                          const Icon(
                                            Icons.star_rounded,
                                            size: 14,
                                            color: Color(0xFFC08A4E),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (node.isPrimary) ...[
                                      const SizedBox(height: 3),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBF2DC),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          'Primary',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF9A6A2F),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ),
                        ),

                        // Type
                        Expanded(
                          flex: 3,
                          child: Text(
                            node.type,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFF5A5248),
                            ),
                          ),
                        ),

                        // City / Region
                        Expanded(
                          flex: 3,
                          child: Text(
                            node.cityRegion,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFF5A5248),
                            ),
                          ),
                        ),

                        // Inventory
                        Expanded(
                          flex: 3,
                          child: Text(
                            node.inventory,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),

                        // Staff
                        Expanded(
                          flex: 2,
                          child: Text(
                            node.staff,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFF5A5248),
                            ),
                          ),
                        ),

                        // Status Pill
                        Expanded(
                          flex: 3,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: node.status == 'active'
                                      ? const Color(0xFFE8F5E9)
                                      : const Color(0xFFF2EEE8),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: _statusColor(node.status),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      node.status,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: _statusColor(node.status),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Right arrow chevron
                        const SizedBox(
                          width: 20,
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: Color(0xFF8E867B),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          );

          if (constraints.maxWidth < 620) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: 620, child: tableWidget),
            );
          }
          return tableWidget;
        },
      ),
    );
  }

  // ========================================================
  // RIGHT: SELECTED LOCATION DETAIL CARD
  // ========================================================
  Widget _buildNodeDetailPanel(LocationNodeData node) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEBE2D5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Selected location label
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF2DC),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'SELECTED LOCATION',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: const Color(0xFF9A6A2F),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Title & Description
          Text(
            node.name,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            node.description,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7A7268),
            ),
          ),
          const SizedBox(height: 14),

          // High-Res Location Photo
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: 16 / 8.5,
              child: Image.asset(
                node.imagePath,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: const Color(0xFFFAF7F2),
                  child: const Center(
                    child: Icon(
                      Icons.storefront_outlined,
                      size: 36,
                      color: Color(0xFFBA8A55),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Key-Value Metadata List
          _buildDetailRow(
            'Location Code',
            node.code,
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Location Type',
            node.type,
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Status',
            node.status,
            valueColor: _statusColor(node.status),
          ),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Address',
            node.fullAddress,
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Time Zone',
            node.timezone,
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 9),
          _buildDetailRow('Store Manager', node.managerName ?? 'Unavailable'),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Team Members',
            node.staffMembers == null
                ? 'Unavailable'
                : '${node.staffMembers} assigned${node.teamMemberNames.isNotEmpty ? " (${node.teamMemberNames.join(", ")})" : ""}',
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 9),
          _buildDetailRow(
            'Assigned Roles',
            node.staffMembers == null
                ? 'Unavailable'
                : node.activeRoles.isEmpty
                ? 'None'
                : node.activeRoles.join(', '),
            valueColor: const Color(0xFF181513),
          ),
          const SizedBox(height: 16),

          // Explicit Operation Permissions Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.shield_outlined,
                      size: 15,
                      color: Color(0xFFB37B42),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'EXPLICIT OPERATION PERMISSIONS',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: const Color(0xFF9A6A2F),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Location visibility does not grant operational access. See the assigned role for access.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Metric Summary 3-Column Boxes
          Row(
            children: [
              // Total SKUs
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEBE2D5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.storefront_outlined,
                            size: 14,
                            color: Color(0xFF8C7F72),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              node.totalSkus?.toString() ?? 'Unavailable',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Total SKUs',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Staff Members
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEBE2D5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.people_outline_rounded,
                            size: 14,
                            color: Color(0xFF8C7F72),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              node.staffMembers?.toString() ?? 'Unavailable',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Staff Members',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Node Status
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEBE2D5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: _statusColor(node.status),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            node.status,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _statusColor(node.status),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Node Status',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_canManage) ...[
            const Text('Editing location details is unavailable.'),
            const SizedBox(height: 10),
            if (!node.isPrimary &&
                (node.status == 'active' || node.status == 'inactive'))
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isChangingStatus || _statusNeedsRefresh
                      ? null
                      : () => _changeStatus(node),
                  icon: const Icon(Icons.power_settings_new_rounded),
                  label: Text(
                    node.status == 'active'
                        ? 'Deactivate Location'
                        : 'Reactivate Location',
                  ),
                ),
              )
            else
              const Text('Changing this location’s status is unavailable.'),
            if (_statusError != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: () => _loadLocations(preferredNodeId: node.id),
                child: const Text('Refresh locations'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Color _statusColor(String status) => switch (status) {
    'active' => const Color(0xFF2E7D32),
    'maintenance' => const Color(0xFF9A6A2F),
    _ => const Color(0xFF6E665B),
  };

  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF7A7268),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: valueColor ?? const Color(0xFF181513),
          ),
        ),
      ],
    );
  }
}
