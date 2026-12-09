// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/theme/threadstock_typography.dart';

import '../widgets/approval_center_view.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/supplier_repository.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../../inventory/presentation/widgets/stock_adjustment_view.dart';
import '../../../sales/data/sales_repository.dart';
import '../../data/dashboard_repository.dart';
import '../widgets/live_dashboard_header.dart';
import '../../domain/dashboard_layout_service.dart';
import '../widgets/dashboard_grid.dart';
import '../widgets/dashboard_customize_toolbar.dart';

enum OverviewPageMode { approvalCenter, operationalOverview }

class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    this.initialMode = OverviewPageMode.operationalOverview,
    this.autoShowSessionExpired = false,
    this.autoShowSwitchBusiness = false,
    this.onNavigateToIndex,
    this.onNavigateToSection,
    this.onTitleChanged,
    this.dashboardRepository,
  });

  final OverviewPageMode initialMode;
  final bool autoShowSessionExpired;
  final bool autoShowSwitchBusiness;
  final ValueChanged<int>? onNavigateToIndex;
  final void Function(int index, {String? title, String? subSection})?
  onNavigateToSection;
  final ValueChanged<String>? onTitleChanged;
  final DashboardRepository? dashboardRepository;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  late OverviewPageMode _mode;
  String _selectedChartTab = '7D';

  late final DashboardRepository _dashboardRepository;
  DashboardData _dashboardData = const DashboardData();
  bool _isLoading = true;
  bool _isFetching = false;
  bool _hasPendingReload = false;
  bool _hasZeroLocations = false;
  bool _supplierSkipped = false;
  String? _lastLoadError;
  bool _isManualRefreshing = false;
  final LocationRepository _locationRepository = LocationRepository();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _dashboardRepository = widget.dashboardRepository ?? DashboardRepository();

    CurrentBusinessService.instance.addListener(_onStateChanged);
    InventoryChangeNotifier.instance.addListener(_onStateChanged);
    CustomerChangeNotifier.instance.addListener(_onStateChanged);
    SalesChangeNotifier.instance.addListener(_onStateChanged);
    ReportingRefreshCoordinator.instance.addListener(_onStateChanged);
    DashboardLayoutService.instance.loadLayout();

    if (_mode == OverviewPageMode.approvalCenter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onTitleChanged?.call('Approval Center');
        }
      });
    }

    _loadDashboardData();
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onStateChanged);
    InventoryChangeNotifier.instance.removeListener(_onStateChanged);
    CustomerChangeNotifier.instance.removeListener(_onStateChanged);
    SalesChangeNotifier.instance.removeListener(_onStateChanged);
    ReportingRefreshCoordinator.instance.removeListener(_onStateChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) {
      DashboardLayoutService.instance.loadLayout();
      _loadDashboardData();
    }
  }

  int _dashboardLoadToken = 0;
  int _dashboardScopeGeneration =
      CurrentBusinessService.instance.locationGeneration;

  String _formatUserFriendlyError(dynamic e) {
    final s = e.toString();
    if (s.contains('SocketException') ||
        s.contains('Connection refused') ||
        s.contains('ClientException') ||
        s.contains('Network connection')) {
      return 'Network connection unavailable. Please check your connection.';
    }
    if (s.contains('42501') ||
        s.contains('permission denied') ||
        s.contains('unauthorized') ||
        s.contains('access denied')) {
      return 'Access denied. You do not have permission to view this data.';
    }
    if (s.contains('401') ||
        s.contains('session expired') ||
        s.contains('JWT expired')) {
      return 'Your session has expired. Please log in again.';
    }
    if (s.contains('TimeoutException')) {
      return 'Server took too long to respond. Please try again.';
    }
    if (s.contains('Cannot determine merchandise refund')) {
      return 'Financial record discrepancy detected in return headers.';
    }
    return s.replaceAll('Exception: ', '').replaceAll('StateError: ', '');
  }

  void _handleManualRefresh() {
    _isManualRefreshing = true;
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    final loadToken = ++_dashboardLoadToken;
    final business = CurrentBusinessService.instance;
    final loadGeneration = business.locationGeneration;
    final bizId = business.currentBusinessId;

    if (loadGeneration != _dashboardScopeGeneration) {
      setState(() {
        _dashboardScopeGeneration = loadGeneration;
        _dashboardData = const DashboardData();
        _hasZeroLocations = false;
        _lastLoadError = null;
        _isLoading = true;
      });
    }

    if (_isFetching) {
      _hasPendingReload = true;
      return;
    }
    _isFetching = true;
    try {
      if (widget.dashboardRepository == null) {
        final locations = await _locationRepository.getLocations(
          businessId: bizId,
          onlyActive: true,
        );

        if (!mounted ||
            loadToken != _dashboardLoadToken ||
            loadGeneration != business.locationGeneration) {
          return;
        }
        if (locations.isEmpty) {
          setState(() {
            _hasZeroLocations = true;
            _isLoading = false;
            _lastLoadError = null;
          });
          return;
        }
      }

      _hasZeroLocations = false;
      _dashboardRepository.locationId = business.currentLocationId;
      _dashboardRepository.chartRange = _selectedChartTab;
      final data = await _dashboardRepository.fetchDashboardData(
        businessId: bizId,
      );
      if (mounted &&
          loadToken == _dashboardLoadToken &&
          bizId == business.currentBusinessId &&
          loadGeneration == business.locationGeneration) {
        setState(() {
          _dashboardData = data;
          _isLoading = false;
          _lastLoadError = null;
        });
        if (_isManualRefreshing) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const ValueKey('dashboard_refresh_success_snackbar'),
              content: Text(
                'Dashboard refreshed',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted && loadToken == _dashboardLoadToken) {
        final friendlyMsg = _formatUserFriendlyError(e);
        setState(() {
          _isLoading = false;
          _lastLoadError = friendlyMsg;
        });
        if (_isManualRefreshing) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const ValueKey('dashboard_refresh_error_snackbar'),
              content: Text(
                'Failed to refresh dashboard: $friendlyMsg',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              backgroundColor: const Color(0xFFDC2626),
              duration: const Duration(seconds: 4),
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: 'Retry',
                textColor: Colors.white,
                onPressed: _handleManualRefresh,
              ),
            ),
          );
        }
      }
    } finally {
      _isFetching = false;
      _isManualRefreshing = false;
      if (mounted && _hasPendingReload) {
        _hasPendingReload = false;
        unawaited(_loadDashboardData());
      }
    }
  }

  Future<String?> _showUnsavedChangesDialog(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Save dashboard changes?',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'You have unsaved changes to your customized dashboard layout.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('discard'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
            ),
            child: Text(
              'Discard',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(fontWeight: FontWeight.w500),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
            ),
            child: Text(
              'Save',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == OverviewPageMode.approvalCenter) {
      return ApprovalCenterView(
        onViewOperationalOverview: () {
          setState(() {
            _mode = OverviewPageMode.operationalOverview;
            widget.onTitleChanged?.call('Overview');
          });
        },
      );
    }

    if (_hasZeroLocations) {
      return _buildZeroLocationsView();
    }

    final isFresh = _dashboardData.isFreshWorkspace;

    return ListenableBuilder(
      listenable: DashboardLayoutService.instance,
      builder: (context, _) {
        final layoutService = DashboardLayoutService.instance;
        final isCustomizing = layoutService.isCustomizing;

        return PopScope(
          canPop: !isCustomizing || !layoutService.isDirty,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            final res = await _showUnsavedChangesDialog(this.context);
            if (!mounted) return;
            if (res == 'save') {
              await layoutService.saveCurrentLayout();
              if (mounted) unawaited(Navigator.of(this.context).maybePop());
            } else if (res == 'discard') {
              layoutService.cancelCustomizing();
              if (mounted) unawaited(Navigator.of(this.context).maybePop());
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Sticky customization toolbar directly beneath ThreadStock app header
              if (isCustomizing)
                Container(
                  color: const Color(0xFFFAF7F2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: const DesktopContentConstraint(
                    verticalPadding: 0,
                    child: DashboardCustomizeToolbar(),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  child: DesktopContentConstraint(
                    verticalPadding: isCustomizing ? 14 : 24,
                    child: _isLoading
                        ? const SizedBox(
                            height: 300,
                            child: Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Color(0xFFC5A059),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : (_lastLoadError != null &&
                                  _dashboardData.userName == null
                              ? _buildErrorStateView(_lastLoadError!)
                              : (isFresh
                                    ? _buildFreshWorkspaceView()
                                    : _buildMatureOperationalView(
                                        isCustomizing,
                                      ))),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFreshWorkspaceView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_lastLoadError != null) _buildStaleDataBanner(),
        // 1. Fresh Hero
        _buildFreshHero(),
        const SizedBox(height: 24),

        // 2. Getting Started Checklist Panel
        ListenableBuilder(
          listenable: AuthorizationService.instance,
          builder: (_, _) => _buildGettingStartedPanel(),
        ),
        const SizedBox(height: 20),

        // 3. Compact Status Summary
        _buildCompactStatusSummary(),
      ],
    );
  }

  Widget _buildMatureOperationalView(bool isCustomizing) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_lastLoadError != null) _buildStaleDataBanner(),
        if (_dashboardData.hasAccountingAnomaly)
          _buildAccountingDiscrepancyBanner(),
        // 1. Greeting Row with Customize trigger
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: _buildGreetingRow()),
            Padding(
              padding: const EdgeInsets.only(
                bottom: 6,
                left: ThreadStockLayout.sectionGap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const ValueKey('dashboard_manual_refresh_button'),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: Color(0xFF8D6433),
                    ),
                    tooltip: 'Refresh Dashboard',
                    onPressed: _handleManualRefresh,
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('dashboard_customize_button'),
                    onPressed: () async {
                      final service = DashboardLayoutService.instance;
                      if (service.isCustomizing) {
                        if (service.isDirty) {
                          final res = await _showUnsavedChangesDialog(context);
                          if (res == 'save') {
                            await service.saveCurrentLayout();
                          } else if (res == 'discard') {
                            service.cancelCustomizing();
                          }
                        } else {
                          service.setCustomizing(false);
                        }
                      } else {
                        service.setCustomizing(true);
                      }
                    },
                    icon: const Icon(
                      Icons.dashboard_customize_outlined,
                      size: 15,
                    ),
                    label: Text(
                      'Customize',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF8D6433),
                      side: const BorderSide(color: Color(0xFFE5DACD)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: ThreadStockLayout.sectionGap),

        // 2. 12-Column Modular Draggable Dashboard Grid
        DashboardGrid(
          data: _dashboardData,
          scrollController: _scrollController,
          hasExternalToolbar: isCustomizing,
          selectedChartTab: _selectedChartTab,
          onChartTabChanged: (tab) {
            setState(() => _selectedChartTab = tab);
            _loadDashboardData();
          },
          onNewSale: _handleStartSale,
          onAddProduct: _handleAddProduct,
          onAdjustStock: _handleAddStock,
          onCreatePO: () {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                3,
                title: 'Create Purchase Order',
                subSection: 'createPo',
              );
            } else {
              widget.onNavigateToIndex?.call(3);
            }
          },
          onCreateTransfer: () {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                4,
                title: 'New Stock Transfer',
                subSection: 'new_transfer',
              );
            } else {
              widget.onNavigateToIndex?.call(4);
            }
          },
          onAddCustomer: () {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                2,
                title: 'Customers',
                subSection: 'customers',
              );
            } else {
              widget.onNavigateToIndex?.call(15);
            }
          },
          onSearch: (query) {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                1,
                title: 'Inventory',
                subSection: 'products',
              );
            }
          },
          onActivateSearch: () {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                1,
                title: 'Inventory',
                subSection: 'products',
              );
            }
          },
          onViewAllActivity: () {
            if (widget.onNavigateToSection != null) {
              widget.onNavigateToSection!(
                1,
                title: 'Stock History',
                subSection: 'history',
              );
            }
          },
          onExploreAi: () => widget.onNavigateToIndex?.call(6),
        ),
      ],
    );
  }

  Widget _buildZeroLocationsView() {
    return SingleChildScrollView(
      child: DesktopContentConstraint(
        verticalPadding: 24,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildGreetingRow(),
            const SizedBox(height: 32),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5DACD)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9F1E5),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFBA8A55).withOpacity(0.3),
                      ),
                    ),
                    child: const Icon(
                      Icons.storefront_outlined,
                      color: Color(0xFFBA8A55),
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'No location configured',
                    style: GoogleFonts.inter(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E1C1A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Add your first location to start inventory and sales.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      color: const Color(0xFF6B655B),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 44,
                    child: ElevatedButton.icon(
                      onPressed: () => _showAddLocationDialog(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(
                        'Add Location',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1C1A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _buildDevDiagnostics(),
          ],
        ),
      ),
    );
  }

  void _showAddLocationDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final streetCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    final postalCtrl = TextEditingController();
    String locationType = 'Retail Store';
    bool isSaving = false;
    String? dialogError;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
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
                      Text(
                        'Add Location',
                        style: ThreadStockTypography.modalTitle(context),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Location Name *',
                      hintText: 'e.g. Flagship Boutique',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: locationType,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      color: const Color(0xFF1E1C1A),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Location Type *',
                      labelStyle: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B6358),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'Retail Store',
                        child: Text(
                          'Retail Store',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'Warehouse',
                        child: Text(
                          'Warehouse',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'Showroom',
                        child: Text(
                          'Showroom',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'Office',
                        child: Text(
                          'Office',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => locationType = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: streetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Street Address',
                      hintText: 'Street address',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: cityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'City',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: postalCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Postal Code',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: isSaving
                            ? null
                            : () => Navigator.of(dialogCtx).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final name = nameCtrl.text.trim();
                                if (name.isEmpty) {
                                  setDialogState(
                                    () =>
                                        dialogError = 'Enter a location name.',
                                  );
                                  return;
                                }
                                setDialogState(() {
                                  isSaving = true;
                                  dialogError = null;
                                });
                                try {
                                  final bizId = CurrentBusinessService
                                      .instance
                                      .currentBusinessId;
                                  final created = await _locationRepository
                                      .createLocation(
                                        name: name,
                                        locationType: locationType,
                                        streetAddress: streetCtrl.text.trim(),
                                        city: cityCtrl.text.trim(),
                                        postalCode: postalCtrl.text.trim(),
                                        businessId: bizId,
                                      );
                                  CurrentBusinessService.instance
                                      .setCurrentLocationId(created.id);
                                  if (context.mounted) {
                                    Navigator.of(dialogCtx).pop();
                                    unawaited(_loadDashboardData());
                                  }
                                } catch (e) {
                                  setDialogState(() {
                                    isSaving = false;
                                    dialogError = 'Could not save location: $e';
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E1C1A),
                          foregroundColor: Colors.white,
                        ),
                        child: isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Save Location'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDevDiagnostics() {
    return const SizedBox.shrink();
  }

  Widget _buildErrorStateView(String error) {
    return Center(
      child: Container(
        key: const ValueKey('dashboard_error_state_view'),
        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5DACD)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: Color(0xFFDC2626),
            ),
            const SizedBox(height: 16),
            Text(
              'Unable to load dashboard data',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E1C1A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: const ValueKey('dashboard_error_retry_button'),
              onPressed: _handleManualRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E1C1A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaleDataBanner() {
    return Container(
      key: const ValueKey('dashboard_stale_data_warning_banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Unable to update data from server. Displaying previously cached snapshot.',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF991B1B),
              ),
            ),
          ),
          TextButton(
            onPressed: _handleManualRefresh,
            child: Text(
              'Retry',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFDC2626),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountingDiscrepancyBanner() {
    final warnings = _dashboardData.diagnosticWarnings;
    final String explanationText;
    if (warnings.any((w) => w.contains('child return lines'))) {
      explanationText =
          'Financial records contain an inconsistent return header (total != subtotal + tax). Merchandise net figures were calculated from authoritative child return lines.';
    } else if (warnings.any((w) => w.contains('no child lines'))) {
      explanationText =
          'Financial records contain an inconsistent return header (total != subtotal + tax) with no child return lines. Merchandise net figures were derived from the authoritative header subtotal.';
    } else {
      explanationText =
          'Financial records contain an inconsistent refund header. Merchandise net figures were derived from authoritative return header fields.';
    }

    return Container(
      key: const ValueKey('dashboard_accounting_discrepancy_banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCD34D)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: Color(0xFFD97706),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              explanationText,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF92400E),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // FRESH WORKSPACE GETTING STARTED COMPONENTS
  // ===========================================================================
  bool get _hasCompleteBusinessSetup =>
      CurrentBusinessService.instance.currentBusiness != null &&
      _dashboardData.totalLocationsCount > 0;

  int get _completedSetupSteps {
    int count = _hasCompleteBusinessSetup ? 1 : 0;
    if (_dashboardData.hasProducts) count++;
    if (_dashboardData.hasStock) count++;
    if (_dashboardData.hasCompletedSale) count++;
    return count;
  }

  Widget _buildFreshHero() {
    final biz = CurrentBusinessService.instance.currentBusiness?.legalName
        .trim();
    final bizName = (biz != null && biz.isNotEmpty) ? biz : 'LaunchGrid';

    return LiveDashboardHeader(
      userName: _dashboardData.userName,
      businessName: bizName,
      locationName: _dashboardData.locationName,
      locationOffset: _dashboardData.timezoneOffset,
      locationTimezone: _dashboardData.timezone,
      isFreshMode: true,
    );
  }

  Widget _buildGettingStartedPanel() {
    final authorization = AuthorizationService.instance;
    final canAddProduct = authorization.can('inventory.manage');
    final canAddSupplier = authorization.can('purchasing.manage');
    final hasBusinessSetup = _hasCompleteBusinessSetup;
    final completed = _completedSetupSteps;
    final hasProducts = _dashboardData.hasProducts;
    final hasStock = _dashboardData.hasStock;
    final hasSale = _dashboardData.hasCompletedSale;
    final hasSuppliers = _dashboardData.hasSuppliers;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E2D9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Section
          Text(
            'GET STARTED',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: const Color(0xFFBA8A55),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  'Get started with ThreadStock',
                  style: GoogleFonts.inter(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),
              Text(
                'Store setup  •  $completed of 4 ready',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF8C7B6B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Complete these steps to start managing stock and making sales.',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF6B655B),
            ),
          ),
          const SizedBox(height: 16),

          // Thin progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: completed / 4.0,
              minHeight: 4,
              backgroundColor: const Color(0xFFEFE9DF),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFFBA8A55),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Step 0: Business & location setup
          _buildChecklistRow(
            isDone: hasBusinessSetup,
            stepNumber: 0,
            title: 'Business & location setup',
            subtitle: hasBusinessSetup
                ? 'Store location and currency configured.'
                : 'Configure business details and store locations.',
          ),
          _buildStepDivider(),

          // Step 1: Add your first product
          _buildChecklistRow(
            isDone: hasProducts,
            isActive: !hasProducts && canAddProduct,
            stepNumber: 1,
            title: 'Add your first product',
            subtitle: hasProducts
                ? '${_dashboardData.totalProductsCount} product${_dashboardData.totalProductsCount == 1 ? '' : 's'} created.'
                : 'Create a product, price it and add variants.',
            action: !hasProducts && canAddProduct
                ? ElevatedButton(
                    key: const ValueKey('fresh_setup_add_product_button'),
                    style: _primaryStepButtonStyle(),
                    onPressed: _handleAddProduct,
                    child: const Text('Add Product'),
                  )
                : null,
          ),
          _buildStepDivider(),

          // Step 2: Add stock
          _buildChecklistRow(
            isDone: hasStock,
            isActive: hasProducts && !hasStock,
            stepNumber: 2,
            title: 'Add stock',
            subtitle: hasStock
                ? '${_dashboardData.totalStockCount} units recorded in inventory.'
                : 'Record opening inventory for your product.',
            action: (hasProducts && !hasStock)
                ? ElevatedButton(
                    key: const ValueKey('fresh_setup_add_stock_button'),
                    style: _primaryStepButtonStyle(),
                    onPressed: _handleAddStock,
                    child: const Text('Add Stock'),
                  )
                : null,
          ),
          _buildStepDivider(),

          // Step 3: Add a supplier (Optional)
          _buildChecklistRow(
            isDone: hasSuppliers || _supplierSkipped,
            stepNumber: 3,
            isOptional: true,
            title: 'Add a supplier',
            subtitle: hasSuppliers
                ? '${_dashboardData.supplierCount} supplier connected.'
                : (_supplierSkipped
                      ? 'Optional step skipped.'
                      : 'Optional — connect a supplier for purchasing.'),
            action: (!hasSuppliers && !_supplierSkipped)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (canAddSupplier) ...[
                        OutlinedButton(
                          key: const ValueKey(
                            'fresh_setup_add_supplier_button',
                          ),
                          style: _secondaryStepButtonStyle(),
                          onPressed: _handleAddSupplier,
                          child: const Text('Add Supplier'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      TextButton(
                        key: const ValueKey('fresh_setup_skip_supplier_button'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF8C7B6B),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        onPressed: () =>
                            setState(() => _supplierSkipped = true),
                        child: const Text('Skip'),
                      ),
                    ],
                  )
                : null,
          ),
          _buildStepDivider(),

          // Step 4: Make your first sale
          _buildChecklistRow(
            isDone: hasSale,
            isActive: hasStock && !hasSale,
            stepNumber: 4,
            title: 'Make your first sale',
            subtitle: hasSale
                ? 'First transaction completed.'
                : 'Open Sales and complete your first transaction.',
            action: (hasStock && !hasSale)
                ? ElevatedButton(
                    key: const ValueKey('fresh_setup_start_sale_button'),
                    style: _primaryStepButtonStyle(),
                    onPressed: _handleStartSale,
                    child: const Text('Start a Sale'),
                  )
                : (!hasSale && !hasStock
                      ? OutlinedButton(
                          key: const ValueKey('fresh_setup_start_sale_button'),
                          style: _mutedStepButtonStyle(),
                          onPressed: _handleStartSale,
                          child: const Text('Start a Sale'),
                        )
                      : null),
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistRow({
    required bool isDone,
    bool isActive = false,
    bool isOptional = false,
    required int stepNumber,
    required String title,
    required String subtitle,
    Widget? action,
  }) {
    Widget indicator;
    if (isDone) {
      indicator = Container(
        width: 26,
        height: 26,
        decoration: const BoxDecoration(
          color: Color(0xFFD1FAE5),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check_rounded,
          size: 16,
          color: Color(0xFF059669),
        ),
      );
    } else if (isActive) {
      indicator = Container(
        width: 26,
        height: 26,
        decoration: const BoxDecoration(
          color: Color(0xFF1E1C1A),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          '$stepNumber',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      );
    } else {
      indicator = Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: const Color(0xFFF3EFEA),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFE2DACF)),
        ),
        alignment: Alignment.center,
        child: Text(
          stepNumber == 0 ? '✓' : '$stepNumber',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF8C7B6B),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          indicator,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: isDone
                            ? FontWeight.w500
                            : (isActive ? FontWeight.w700 : FontWeight.w600),
                        color: isDone
                            ? const Color(0xFF1E1C1A)
                            : (isActive
                                  ? const Color(0xFF1E1C1A)
                                  : const Color(0xFF5E574E)),
                      ),
                    ),
                    if (isOptional && !isDone) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5EFE6),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Optional',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF8C7B6B),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF8C7B6B),
                  ),
                ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 16), action],
        ],
      ),
    );
  }

  Widget _buildStepDivider() {
    return const Divider(height: 1, color: Color(0xFFF0EBE1));
  }

  ButtonStyle _primaryStepButtonStyle() {
    return ElevatedButton.styleFrom(
      backgroundColor: const Color(0xFF1E1C1A),
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      textStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600),
    );
  }

  ButtonStyle _secondaryStepButtonStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: const Color(0xFF1E1C1A),
      side: const BorderSide(color: Color(0xFFD5CDC2)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      textStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600),
    );
  }

  ButtonStyle _mutedStepButtonStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: const Color(0xFF8C7B6B),
      side: const BorderSide(color: Color(0xFFE2DACF)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      textStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w500),
    );
  }

  Widget _buildCompactStatusSummary() {
    final sym = _dashboardData.currencySymbol;
    final salesCents = _dashboardData.todaySalesCents;
    final salesFormatted = '$sym${(salesCents / 100).toStringAsFixed(0)}';
    final totalStock = _dashboardData.totalStockCount;
    final totalProducts = _dashboardData.totalProductsCount;
    final scopeName =
        (_dashboardData.locationName != null &&
            _dashboardData.locationName!.isNotEmpty)
        ? _dashboardData.locationName!
        : 'All Locations';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F7F3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEBE4D8)),
      ),
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _statusSummaryItem('Products', '$totalProducts'),
          Container(width: 1, height: 14, color: const Color(0xFFDFD7CA)),
          _statusSummaryItem('Stock', '$totalStock', scope: scopeName),
          Container(width: 1, height: 14, color: const Color(0xFFDFD7CA)),
          _statusSummaryItem('Sales', salesFormatted),
        ],
      ),
    );
  }

  Widget _statusSummaryItem(String label, String value, {String? scope}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF8C7B6B),
          ),
        ),
        if (scope != null) ...[
          Text(
            '($scope) ',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF8C7B6B),
            ),
          ),
        ],
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF1E1C1A),
          ),
        ),
      ],
    );
  }

  void _handleAddProduct() {
    if (!AuthorizationService.instance.can('inventory.manage')) return;
    if (widget.onNavigateToSection != null) {
      widget.onNavigateToSection!(1, title: 'Add Product');
    } else {
      widget.onNavigateToIndex?.call(1);
    }
  }

  void _handleAddStock() {
    if (_dashboardData.totalProductsCount == 1) {
      _openStockAdjustmentDialog(_dashboardData.firstProductId);
    } else {
      if (widget.onNavigateToSection != null) {
        widget.onNavigateToSection!(1, title: 'Stock Adjustment');
      } else {
        widget.onNavigateToIndex?.call(1);
      }
    }
  }

  void _openStockAdjustmentDialog(String? productId) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 750),
          child: StockAdjustmentView(
            initialProductId: productId,
            initialAdjustmentType: StockAdjustmentType.add,
            onAdjustStockCompleted: () {
              Navigator.of(ctx).pop();
              _loadDashboardData();
            },
          ),
        ),
      ),
    );
  }

  void _handleAddSupplier() {
    if (!AuthorizationService.instance.can('purchasing.manage')) return;
    _showAddSupplierDialog();
  }

  void _showAddSupplierDialog() {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (businessId == null) return;
    final authGeneration = AuthService.authGeneration;
    bool isCurrentWorkspace() =>
        mounted &&
        AuthService.authGeneration == authGeneration &&
        CurrentBusinessService.instance.currentBusinessId == businessId;

    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Add Supplier',
            style: ThreadStockTypography.modalTitle(context),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('supplier_name_input'),
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Supplier Name *',
                    hintText: 'e.g. Acme Fabrics Ltd.',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Contact Email',
                    hintText: 'orders@acmefabrics.com',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Contact Phone',
                    hintText: '+91 98765 43210',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('save_supplier_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E1C1A),
                foregroundColor: Colors.white,
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      if (!isCurrentWorkspace() ||
                          !AuthorizationService.instance.can(
                            'purchasing.manage',
                          )) {
                        Navigator.of(ctx).pop();
                        return;
                      }
                      setDialogState(() => isSaving = true);
                      try {
                        await SupplierRepository().createSupplier(
                          businessId: businessId,
                          name: name,
                          contactEmail: emailCtrl.text.trim().isEmpty
                              ? null
                              : emailCtrl.text.trim(),
                          contactPhone: phoneCtrl.text.trim().isEmpty
                              ? null
                              : phoneCtrl.text.trim(),
                        );
                        if (!isCurrentWorkspace()) return;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        unawaited(_loadDashboardData());
                      } catch (e) {
                        if (!ctx.mounted || !isCurrentWorkspace()) return;
                        setDialogState(() => isSaving = false);
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text('Error saving supplier: $e')),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save Supplier'),
            ),
          ],
        ),
      ),
    );
  }

  void _handleStartSale() {
    if (!_dashboardData.hasStock) {
      _showAddStockRequiredNotice();
      return;
    }
    if (widget.onNavigateToSection != null) {
      widget.onNavigateToSection!(2, title: 'New Sale', subSection: 'newSale');
    } else {
      widget.onNavigateToIndex?.call(2);
    }
  }

  void _showAddStockRequiredNotice() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(Icons.info_outline, color: Color(0xFFBA8A55), size: 22),
            const SizedBox(width: 8),
            Text(
              'Stock Required',
              style: ThreadStockTypography.modalTitle(context),
            ),
          ],
        ),
        content: Text(
          'Add stock before starting a sale.',
          style: GoogleFonts.inter(
            fontSize: 14,
            color: const Color(0xFF5E574E),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('notice_add_stock_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              _handleAddStock();
            },
            child: const Text('Add Stock'),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 1. GREETING ROW
  // ===========================================================================
  Widget _buildGreetingRow() {
    final biz = CurrentBusinessService.instance.currentBusiness?.legalName
        .trim();
    final bizName = (biz != null && biz.isNotEmpty) ? biz : 'LaunchGrid';

    return LiveDashboardHeader(
      userName: _dashboardData.userName,
      businessName: bizName,
      locationName: _dashboardData.locationName,
      locationOffset: _dashboardData.timezoneOffset,
      locationTimezone: _dashboardData.timezone,
      isFreshMode: false,
    );
  }
}
