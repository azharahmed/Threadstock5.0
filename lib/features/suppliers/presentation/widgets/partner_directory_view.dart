import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../inventory/data/supplier_repository.dart';
import '../../../inventory/domain/models/supplier.dart';
import '../../../inventory/domain/models/supplier_summary.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/theme/threadstock_typography.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class SupplierDirectoryItem {
  SupplierDirectoryItem({
    required this.summary,
    this.location = 'Not specified',
    String? initials,
    this.category = 'General',
    this.contactRole = 'Supplier Partner',
    this.address = 'Not specified',
    this.website = '—',
    this.isSelected = false,
  }) : initials = initials ?? _deriveInitials(summary.supplier.name);

  final SupplierSummary summary;
  final String location;
  final String initials;
  final String category;
  final String contactRole;
  final String address;
  final String website;
  bool isSelected;

  static String _deriveInitials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'SU';
    return trimmed.length >= 2
        ? trimmed.substring(0, 2).toUpperCase()
        : trimmed.toUpperCase();
  }

  // Delegated accessors providing 100% shared model fidelity across Table and Detail Panel:
  String get id => summary.supplier.id;
  String get name => summary.supplier.name;
  Supplier get supplier => summary.supplier;
  int get activePoCount => summary.activePoCount;
  String get activePos => summary.activePosLabel;
  int get totalPoCount => summary.totalPoCount;
  int get receivedPoCount => summary.receivedPoCount;
  double? get rating => summary.rating;
  String get ratingStatus => summary.ratingStatus;
  bool get isPreferred => summary.preferred;
  String get leadTime => summary.leadTime;
  List<SupplierRecentOrder> get recentOrders => summary.recentOrders;
  String get status => summary.supplier.status.toLowerCase() == 'active'
      ? 'Active'
      : 'Inactive';
  Color get statusBg => summary.supplier.status.toLowerCase() == 'active'
      ? const Color(0xFFDCFCE7)
      : const Color(0xFFF1F5F9);
  Color get statusColor => summary.supplier.status.toLowerCase() == 'active'
      ? const Color(0xFF15803D)
      : const Color(0xFF64748B);
  String get contactName => summary.supplier.name;
  String get email => summary.supplier.contactEmail?.trim().isNotEmpty == true
      ? summary.supplier.contactEmail!
      : 'No email provided';
  String get phone => summary.supplier.contactPhone?.trim().isNotEmpty == true
      ? summary.supplier.contactPhone!
      : 'No phone provided';
}

typedef SupplierOrderSummary = SupplierRecentOrder;

class PartnerDirectoryView extends StatefulWidget {
  const PartnerDirectoryView({
    super.key,
    this.onViewFullProfile,
    this.onAddSupplier,
    this.onCreatePurchaseOrder,
  });

  final ValueChanged<SupplierDirectoryItem>? onViewFullProfile;
  final VoidCallback? onAddSupplier;
  final void Function(String supplierId, String supplierName)?
  onCreatePurchaseOrder;

  @override
  State<PartnerDirectoryView> createState() => _PartnerDirectoryViewState();
}

class _PartnerDirectoryViewState extends State<PartnerDirectoryView> {
  int _selectedPillTab = 0; // 0: All, 1: Active, 2: Inactive, 3: Preferred
  final TextEditingController _searchController = TextEditingController();
  String _selectedCategory = 'All Categories';
  String _selectedStatus = 'All Status';
  String _selectedSort = 'Sort by: Name';
  int _currentPage = 1;

  final SupplierRepository _supplierRepository = SupplierRepository();
  List<SupplierDirectoryItem> _suppliers = [];
  SupplierDirectoryItem? _selectedPartner;
  bool _isLoading = true;
  String? _errorMessage;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _loadSuppliers();
    InventoryChangeNotifier.instance.addListener(_onExternalInvalidation);
    ReportingRefreshCoordinator.instance.addListener(_onExternalInvalidation);
    CurrentBusinessService.instance.addListener(_onBusinessChanged);
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _onBusinessChanged() {
    if (!mounted) return;
    setState(() {
      _suppliers = [];
      _selectedPartner = null;
      _errorMessage = null;
    });
    _loadSuppliers();
  }

  void _onExternalInvalidation() {
    if (mounted) {
      _loadSuppliers();
    }
  }

  Future<void> _loadSuppliers() async {
    final gen = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final summaries = await _supplierRepository.getSupplierSummaries();
      if (!mounted || gen != _loadGeneration) return;
      final mapped = summaries.map((summary) {
        return SupplierDirectoryItem(summary: summary);
      }).toList();

      final previousSelectedId = _selectedPartner?.id;
      SupplierDirectoryItem? newSelected;
      if (previousSelectedId != null && previousSelectedId.isNotEmpty) {
        newSelected = mapped.where((s) => s.id == previousSelectedId).firstOrNull;
      }
      newSelected ??= mapped.firstOrNull;
      if (newSelected != null) {
        newSelected.isSelected = true;
      }

      setState(() {
        _suppliers = mapped;
        _selectedPartner = newSelected;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      AppLogger.warn('PartnerDirectoryView', 'Error loading suppliers in directory: $e');
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _suppliers = [];
        _selectedPartner = null;
        _isLoading = false;
        _errorMessage = 'Unable to load suppliers. Please check your network or access permissions.';
      });
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    InventoryChangeNotifier.instance.removeListener(_onExternalInvalidation);
    ReportingRefreshCoordinator.instance.removeListener(_onExternalInvalidation);
    CurrentBusinessService.instance.removeListener(_onBusinessChanged);
    _searchController.dispose();
    super.dispose();
  }

  List<SupplierDirectoryItem> get _filteredSuppliers {
    final query = _searchController.text.trim().toLowerCase();
    final list = _suppliers.where((item) {
      if (_selectedPillTab == 1 &&
          item.status != 'Active' &&
          item.status != 'Preferred') {
        return false;
      }
      if (_selectedPillTab == 2 &&
          item.status != 'Inactive' &&
          item.status != 'On Hold') {
        return false;
      }
      if (_selectedPillTab == 3 && !item.isPreferred) return false;

      if (_selectedCategory != 'All Categories' &&
          item.category != _selectedCategory) {
        return false;
      }
      if (_selectedStatus != 'All Status' && item.status != _selectedStatus) {
        return false;
      }

      if (query.isNotEmpty) {
        final matches =
            item.name.toLowerCase().contains(query) ||
            item.location.toLowerCase().contains(query) ||
            item.category.toLowerCase().contains(query) ||
            item.contactName.toLowerCase().contains(query);
        if (!matches) return false;
      }
      return true;
    }).toList();

    if (_selectedSort == 'Sort by: Name') {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else if (_selectedSort == 'Sort by: Status') {
      list.sort((a, b) => a.status.compareTo(b.status));
    } else if (_selectedSort == 'Sort by: Rating') {
      list.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    }
    return list;
  }

  void _showAddSupplierModal() {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    bool isSaving = false;
    String? nameError;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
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
                  Icons.business_outlined,
                  color: Color(0xFF92400E),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Add New Supplier Partner',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  onChanged: (_) {
                    if (nameError != null) {
                      setModalState(() => nameError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Company / Mill Name',
                    errorText: nameError,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  decoration: InputDecoration(
                    labelText: 'Contact Email',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  decoration: InputDecoration(
                    labelText: 'Contact Phone',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
              ],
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
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setModalState(() => nameError = 'Name is required');
                        return;
                      }
                      setModalState(() => isSaving = true);
                      try {
                        await _supplierRepository.createSupplier(
                          name: name,
                          contactEmail: emailCtrl.text.trim().isEmpty
                              ? null
                              : emailCtrl.text.trim(),
                          contactPhone: phoneCtrl.text.trim().isEmpty
                              ? null
                              : phoneCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Supplier partner "$name" registered into directory.',
                            ),
                            backgroundColor: const Color(0xFF181513),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        unawaited(_loadSuppliers());
                      } catch (e) {
                        setModalState(() => isSaving = false);
                        final message = e
                            .toString()
                            .replaceAll('Exception: ', '')
                            .replaceAll('Bad state: ', '')
                            .replaceAll('ArgumentError: ', '');
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(message),
                            backgroundColor: Colors.red[800],
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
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
                  : const Text('Add Partner'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditPartnerModal(SupplierDirectoryItem item) {
    final nameCtrl = TextEditingController(text: item.name);
    final emailCtrl = TextEditingController(
      text: item.email == 'Not provided' ? '' : item.email,
    );
    final phoneCtrl = TextEditingController(
      text: item.phone == 'Not provided' ? '' : item.phone,
    );
    bool isSaving = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Edit Supplier Partner',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Supplier Name *',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Acme Fabrics Ltd',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Contact Email',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    hintText: 'e.g. supplier@domain.com',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Contact Phone',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: 'e.g. +91 98765 43210',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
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
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      setModalState(() => isSaving = true);
                      try {
                        await _supplierRepository.updateSupplier(
                          id: item.id,
                          name: name,
                          contactEmail: emailCtrl.text.trim().isEmpty
                              ? null
                              : emailCtrl.text.trim(),
                          contactPhone: phoneCtrl.text.trim().isEmpty
                              ? null
                              : phoneCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Supplier "$name" updated successfully.'),
                            backgroundColor: const Color(0xFF181513),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        unawaited(_loadSuppliers());
                      } catch (e) {
                        setModalState(() => isSaving = false);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text(
                              'Failed to update supplier. Please check connection.',
                            ),
                            backgroundColor: Colors.red[800],
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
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
                  : const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeactivatePartner(SupplierDirectoryItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Deactivate Supplier',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to deactivate ${item.name}? This supplier will be marked as inactive.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await _supplierRepository.deactivateSupplier(item.id);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Supplier "${item.name}" marked as inactive.'),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                unawaited(_loadSuppliers());
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text(
                      'Failed to deactivate supplier. Please check connection.',
                    ),
                    backgroundColor: Colors.red[800],
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
  }

  void _confirmActivatePartner(SupplierDirectoryItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Activate Supplier',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to activate ${item.name}? This supplier will be marked as active and available for purchase orders.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await _supplierRepository.activateSupplier(item.id);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Supplier "${item.name}" marked as active.'),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                unawaited(_loadSuppliers());
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text(
                      'Failed to activate supplier. Please check connection.',
                    ),
                    backgroundColor: Colors.red[800],
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Activate'),
          ),
        ],
      ),
    );
  }

  void _showAiInsightsModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'AI Supply Chain Risk & Opportunity Radar',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ThreadStock AI will generate risk & opportunity recommendations once purchase order histories and vendor lead time records become available.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF4B5563),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header: Partners & Manufacturers + Export + Add Supplier
          _buildHeader(),
          const SizedBox(height: 16),

          // 2. Filter Pills Row
          _buildFilterPillsRow(),
          const SizedBox(height: 16),

          // 3. Search + Dropdowns Row
          _buildSearchAndFiltersRow(),
          const SizedBox(height: 20),

          // 4. Main Body: Left Table (70%) + Right Selected Partner Sidebar (30%)
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 1060;

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Data Table & Pagination (~70%)
                    Expanded(
                      flex: 70,
                      child: Column(
                        children: [
                          _buildSuppliersTable(),
                          const SizedBox(height: 14),
                          _buildPaginationRow(),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),

                    // Right Selected Partner Card (~30%)
                    Expanded(flex: 30, child: _buildSelectedPartnerSidebar()),
                  ],
                );
              }

              // Stacked for narrower displays
              return Column(
                children: [
                  _buildSuppliersTable(),
                  const SizedBox(height: 14),
                  _buildPaginationRow(),
                  const SizedBox(height: 24),
                  _buildSelectedPartnerSidebar(),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // 5. Bottom AI Supply Chain Banner
          _buildAiBanner(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // 1. Header
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Partners & Manufacturers',
                style: ThreadStockTypography.pageTitle(context),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage your supplier network and build stronger partnerships.',
                style: ThreadStockTypography.pageSubtitle(context),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Row(
          children: [
            // Export Directory
            OutlinedButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Downloading Partners & Manufacturers Directory (CSV)...',
                    ),
                    backgroundColor: Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              icon: const Icon(Icons.file_download_outlined, size: 16),
              label: const Text('Export Directory'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),

            // + Add Supplier
            ElevatedButton.icon(
              onPressed: widget.onAddSupplier ?? _showAddSupplierModal,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Supplier'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 2. Filter Pills Row
  Widget _buildFilterPillsRow() {
    final allCount = _suppliers.length;
    final activeCount = _suppliers
        .where((s) => s.status == 'Active' || s.status == 'Preferred')
        .length;
    final inactiveCount = _suppliers
        .where((s) => s.status == 'Inactive' || s.status == 'On Hold')
        .length;
    final preferredCount = _suppliers.where((s) => s.isPreferred).length;

    return Row(
      children: [
        _buildPillTab('All Suppliers', allCount, 0),
        const SizedBox(width: 10),
        _buildPillTab('Active', activeCount, 1),
        const SizedBox(width: 10),
        _buildPillTab('Inactive', inactiveCount, 2),
        const SizedBox(width: 10),
        _buildPillTab('Preferred Network', preferredCount, 3),
      ],
    );
  }

  Widget _buildPillTab(String label, int count, int index) {
    final isSelected = _selectedPillTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedPillTab = index),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6B584B) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF6B584B)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF4B5563),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF866E5E)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 3. Search and Filters Row
  Widget _buildSearchAndFiltersRow() {
    return Row(
      children: [
        // Search field
        Expanded(
          flex: 4,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF9CA3AF),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: GoogleFonts.inter(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Search supplier name, contact, or category...',
                      hintStyle: TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 13,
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
        ),
        const SizedBox(width: 12),

        // All Categories dropdown
        _buildDropdownButton(
          value: _selectedCategory,
          items: const [
            'All Categories',
            'Fabrics',
            'Denim & Twill',
            'Yarns & Wool',
            'Hardware',
            'Knitwear',
            'Packaging',
          ],
          onChanged: (val) =>
              setState(() => _selectedCategory = val ?? 'All Categories'),
        ),
        const SizedBox(width: 10),

        // All Status dropdown
        _buildDropdownButton(
          value: _selectedStatus,
          items: const [
            'All Status',
            'Preferred',
            'Active',
            'On Hold',
            'Inactive',
          ],
          onChanged: (val) =>
              setState(() => _selectedStatus = val ?? 'All Status'),
        ),
        const SizedBox(width: 10),

        // Sort by dropdown
        _buildDropdownButton(
          value: _selectedSort,
          items: const [
            'Sort by: Name',
            'Sort by: Lead Time',
            'Sort by: Rating',
            'Sort by: Active POs',
          ],
          onChanged: (val) =>
              setState(() => _selectedSort = val ?? 'Sort by: Name'),
        ),
      ],
    );
  }

  Widget _buildDropdownButton({
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: Color(0xFF6B7280),
          ),
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF374151),
          ),
          items: items
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  // 4. Suppliers Table
  Widget _buildSuppliersTable() {
    if (_isLoading) {
      return Container(
        height: 220,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        alignment: Alignment.center,
        child: const CircularProgressIndicator(
          strokeWidth: 2,
          color: Color(0xFF181513),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFDE8E8)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Color(0xFFFDE8E8),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 24,
                color: Color(0xFFC81E1E),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Failed to load suppliers',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _loadSuppliers,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF181513),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
          ],
        ),
      );
    }

    if (_suppliers.isEmpty) {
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
            const Icon(
              Icons.business_outlined,
              size: 44,
              color: Color(0xFF9CA3AF),
            ),
            const SizedBox(height: 12),
            Text(
              'No suppliers registered yet',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Add your first supplier partner to begin tracking purchase orders and lead times.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          // Table Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Checkbox(
                    value:
                        _suppliers.isNotEmpty &&
                        _suppliers.every((s) => s.isSelected),
                    onChanged: (val) {
                      setState(() {
                        final v = val ?? false;
                        for (final s in _suppliers) {
                          s.isSelected = v;
                        }
                      });
                    },
                    activeColor: const Color(0xFFD97706),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 30,
                  child: ThreadStockTooltip.fromKey(
                    TooltipKey.supplier,
                    child: Text(
                      'Supplier',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 16,
                  child: Text(
                    'Category',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: ThreadStockTooltip.fromKey(
                    TooltipKey.leadTime,
                    child: Text(
                      'Lead Time',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: ThreadStockTooltip(
                    title: 'Active POs',
                    description:
                        'Count of draft, pending, or in-transit purchase orders associated with this vendor.',
                    icon: Icons.receipt_long_rounded,
                    accent: TooltipAccent.purchasing,
                    child: Text(
                      'Active POs',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 12,
                  child: ThreadStockTooltip.fromKey(
                    TooltipKey.status,
                    child: Text(
                      'Status',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 12,
                  child: Text(
                    'Rating',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                const SizedBox(
                  width: 32,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Rows
          if (_filteredSuppliers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _searchController.text.trim().isNotEmpty
                          ? Icons.search_off_rounded
                          : Icons.filter_list_off_rounded,
                      size: 28,
                      color: const Color(0xFF9CA3AF),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _searchController.text.trim().isNotEmpty
                          ? 'No suppliers match "${_searchController.text.trim()}"'
                          : 'No suppliers match the current filters.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF4B5563),
                      ),
                    ),
                    if (_searchController.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () {
                          _searchController.clear();
                        },
                        icon: const Icon(Icons.clear_rounded, size: 14),
                        label: const Text('Clear search'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFD97706),
                          textStyle: GoogleFonts.inter(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            for (final item in _filteredSuppliers) ...[
              _buildSupplierRow(item),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],
        ],
      ),
    );
  }

  Widget _buildSupplierRow(SupplierDirectoryItem item) {
    final isSelectedRow = _selectedPartner?.id == item.id;

    return ThreadStockHoverRow(
      isSelected: isSelectedRow,
      onTap: () {
        setState(() {
          _selectedPartner = item;
          for (final s in _suppliers) {
            s.isSelected = (s.id == item.id);
          }
        });
      },
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // Checkbox
          SizedBox(
            width: 24,
            child: Checkbox(
              value: item.isSelected,
              onChanged: (val) {
                setState(() {
                  item.isSelected = val ?? false;
                  if (item.isSelected) {
                    _selectedPartner = item;
                  }
                });
              },
              activeColor: const Color(0xFFD97706),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Supplier Initials + Name + Location + Preferred Crown
          Expanded(
            flex: 30,
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFBF4EB),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    item.initials,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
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
                          if (item.isPreferred) ...[
                            const Text('👑', style: TextStyle(fontSize: 12)),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              item.name,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF111827),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        item.location,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF6B7280),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Category
          Expanded(
            flex: 16,
            child: Text(
              item.category,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF4B5563),
              ),
            ),
          ),

          // Lead Time
          Expanded(
            flex: 13,
            child: Text(
              item.leadTime,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF374151),
              ),
            ),
          ),

          // Active POs
          Expanded(
            flex: 13,
            child: Text(
              item.activePos,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF111827),
              ),
            ),
          ),

          // Status Pill
          Expanded(
            flex: 12,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: item.statusBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.status,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: item.statusColor,
                  ),
                ),
              ),
            ),
          ),

          // Rating
          Expanded(
            flex: 12,
            child: (item.rating != null && item.rating! > 0)
                ? Row(
                    children: List.generate(5, (starIdx) {
                      return Icon(
                        Icons.star_rounded,
                        size: 14,
                        color: starIdx < item.rating!
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFFD1D5DB),
                      );
                    }),
                  )
                : Text(
                    item.ratingStatus,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
          ),

          // Actions Menu
          SizedBox(
            width: 32,
            child: Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: Color(0xFF6B7280),
                  size: 18,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                color: Colors.white,
                onSelected: (val) {
                  if (val == 'view_profile') {
                    widget.onViewFullProfile?.call(item);
                  } else if (val == 'edit') {
                    _showEditPartnerModal(item);
                  } else if (val == 'new_po') {
                    widget.onCreatePurchaseOrder?.call(item.id, item.name);
                  } else if (val == 'deactivate') {
                    _confirmDeactivatePartner(item);
                  } else if (val == 'activate') {
                    _confirmActivatePartner(item);
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'view_profile',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.visibility_outlined,
                          size: 16,
                          color: Color(0xFF6B7280),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'View Full Profile',
                            style: GoogleFonts.inter(fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Color(0xFF6B7280),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Edit',
                            style: GoogleFonts.inter(fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'new_po',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.add_shopping_cart_outlined,
                          size: 16,
                          color: Color(0xFF6B7280),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Create Purchase Order',
                            style: GoogleFonts.inter(fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: item.status.toLowerCase() == 'inactive'
                        ? 'activate'
                        : 'deactivate',
                    child: Row(
                      children: [
                        Icon(
                          item.status.toLowerCase() == 'inactive'
                              ? Icons.check_circle_outline
                              : Icons.block_outlined,
                          size: 16,
                          color: item.status.toLowerCase() == 'inactive'
                              ? const Color(0xFF10B981)
                              : const Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.status.toLowerCase() == 'inactive'
                                ? 'Activate'
                                : 'Deactivate',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: item.status.toLowerCase() == 'inactive'
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFDC2626),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Pagination Row
  Widget _buildPaginationRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          _suppliers.isEmpty
              ? 'No suppliers'
              : 'Showing ${_filteredSuppliers.length} of ${_suppliers.length} suppliers',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6B7280),
          ),
        ),
        Row(
          children: [
            _buildPageNavButton(
              icon: Icons.chevron_left_rounded,
              isEnabled: false,
            ),
            const SizedBox(width: 6),
            _buildPageNumberButton(1, isActive: _currentPage == 1),
            const SizedBox(width: 6),
            _buildPageNumberButton(2, isActive: _currentPage == 2),
            const SizedBox(width: 6),
            _buildPageNavButton(
              icon: Icons.chevron_right_rounded,
              isEnabled: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPageNumberButton(int page, {required bool isActive}) {
    return InkWell(
      onTap: () => setState(() => _currentPage = page),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFFFBF4EB) : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isActive ? const Color(0xFFD5C9BC) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          '$page',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? const Color(0xFFB45309) : const Color(0xFF4B5563),
          ),
        ),
      ),
    );
  }

  Widget _buildPageNavButton({
    required IconData icon,
    required bool isEnabled,
  }) {
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Icon(
        icon,
        size: 18,
        color: isEnabled ? const Color(0xFF374151) : const Color(0xFFD1D5DB),
      ),
    );
  }

  // 5. Right Sidebar: Selected Partner
  Widget _buildSelectedPartnerSidebar() {
    final p = _selectedPartner;
    if (p == null) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.business_outlined,
              size: 36,
              color: Color(0xFF9CA3AF),
            ),
            const SizedBox(height: 10),
            Text(
              'No supplier selected',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Selected Partner + More
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Selected Partner',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
                const Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: Color(0xFF6B7280),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Banner Header
          ClipRRect(
            borderRadius: BorderRadius.zero,
            child: Container(
              height: 120,
              width: double.infinity,
              decoration: const BoxDecoration(color: Color(0xFFF8FAFC)),
              child: const Center(
                child: Icon(
                  Icons.business_outlined,
                  size: 36,
                  color: Color(0xFFCBD5E1),
                ),
              ),
            ),
          ),

          // Partner Identity Row
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFBF4EB),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        p.initials,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  p.name,
                                  style: GoogleFonts.inter(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF111827),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (p.isPreferred) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDCFCE7),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Preferred',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF15803D),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'ID: ${p.id}',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(
                                Icons.location_on,
                                size: 12,
                                color: Color(0xFF9CA3AF),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                p.location,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: p.statusBg,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  p.status,
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.statusColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  p.activePos,
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                const SizedBox(height: 14),

                // CONTACT INFORMATION
                Text(
                  'CONTACT INFORMATION',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF6B7280),
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 12),

                // Contact Name
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.person_outline_rounded,
                      size: 16,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.contactName,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                          Text(
                            p.contactRole,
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
                const SizedBox(height: 10),

                // Email
                Row(
                  children: [
                    const Icon(
                      Icons.mail_outline_rounded,
                      size: 16,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        p.email,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF374151),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Phone
                Row(
                  children: [
                    const Icon(
                      Icons.phone_outlined,
                      size: 16,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      p.phone,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF374151),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Address
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        p.address,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF374151),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Website
                Row(
                  children: [
                    const Icon(
                      Icons.language_rounded,
                      size: 16,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              p.website,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF374151),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.open_in_new_rounded,
                            size: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                const SizedBox(height: 14),

                // RECENT ORDER HISTORY
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'RECENT ORDER HISTORY',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF6B7280),
                        letterSpacing: 0.3,
                      ),
                    ),
                    InkWell(
                      onTap: () => widget.onViewFullProfile?.call(p),
                      child: Row(
                        children: [
                          Text(
                            'View All',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFB45309),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 12,
                            color: Color(0xFFB45309),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (p.recentOrders.isNotEmpty) ...[
                  for (final order in p.recentOrders) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        order.poNumber,
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF111827),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: order.statusBg,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            order.status,
                                            style: GoogleFonts.inter(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: order.statusColor,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  order.date,
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                            if (order.totalUnits > 0 || order.totalAmountCents > 0) ...[
                              const SizedBox(height: 5),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    order.formattedUnits,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      color: const Color(0xFF6B7280),
                                    ),
                                  ),
                                  Text(
                                    order.formattedTotal,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF111827),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No active orders logged.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // View Full Profile Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => widget.onViewFullProfile?.call(p),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF181513),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      textStyle: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('View Full Profile'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 6. Bottom AI Banner
  Widget _buildAiBanner() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(Icons.auto_awesome, color: Color(0xFFD97706), size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stronger Supply Chains with AI',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Get insights on supplier performance, lead time trends, and risk alerts.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton(
            onPressed: _showAiInsightsModal,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB45309),
              side: const BorderSide(color: Color(0xFFF59E0B)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              textStyle: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Text('Explore AI Insights'),
                SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
