import 'dart:async';
// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/threadstock_typography.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/network/realtime_sync_service.dart';
import '../../../../core/storage/signed_media_url_service.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../data/category_repository.dart';
import '../../data/inventory_repository.dart';
import '../../data/location_repository.dart';
import '../../data/product_media_repository.dart';
import '../../data/product_repository.dart';
import '../../data/supplier_repository.dart';
import '../../domain/models/product_category.dart';
import '../../domain/models/product_image_item.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/models/product_inventory_summary.dart';
import '../../domain/models/stock_location.dart';
import '../../domain/models/supplier.dart';
import '../../domain/inventory_change_notifier.dart';
import '../../domain/services/product_image_resolver.dart';
import '../../../sales/data/sales_repository.dart';
import '../../data/product_activity_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import 'package:intl/intl.dart';

import 'add_product_variant_dialog.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'inventory_products/inventory_products_models.dart';
part 'inventory_products/inventory_products_widgets.dart';
part 'inventory_products/inventory_products_dialogs.dart';
part 'inventory_products/inventory_products_drawer.dart';
part 'inventory_products/inventory_products_table.dart';
part 'inventory_products/inventory_products_header_filters.dart';


class InventoryProductsView extends StatefulWidget {
  const InventoryProductsView({
    super.key,
    this.onAddProduct,
    this.onImport,
    this.onStockCount,
    this.onAdjustStock,
    this.onStockHistory,
    this.onDamagedStock,
    this.onAgeingReport,
    this.onViewProductDetails,
    this.onEditProduct,
    this.onAdjustProductStock,
    this.onProductStockHistory,
    this.inventoryRepository,
    this.productRepository,
    this.locationRepository,
    this.categoryRepository,
    this.supplierRepository,
    this.businessId,
    this.locationId,
    this.onReplenish,
    this.onTransfer,
    this.initialSortColumn,
    this.initialSortAscending,
    this.onSortChanged,
    this.initialStatusFilter,
  });

  final VoidCallback? onAddProduct;
  final VoidCallback? onImport;
  final VoidCallback? onStockCount;
  final VoidCallback? onAdjustStock;
  final VoidCallback? onStockHistory;
  final VoidCallback? onDamagedStock;
  final VoidCallback? onAgeingReport;
  final ValueChanged<String>? onViewProductDetails;
  final ValueChanged<String>? onEditProduct;
  final ValueChanged<String>? onAdjustProductStock;
  final ValueChanged<String>? onProductStockHistory;
  final void Function({
    required String productId,
    required String productName,
    String? sku,
    String? variantId,
    String? variantName,
    String? supplierId,
    String? supplierName,
    String? locationId,
    int? costPrice,
    int? available,
  })?
  onReplenish;
  final void Function({
    required String productId,
    required String productName,
    String? sourceLocationName,
    String? destinationLocationName,
    String? sourceLocationId,
    String? destinationLocationId,
    String? variantId,
  })?
  onTransfer;
  final InventoryRepository? inventoryRepository;
  final ProductRepository? productRepository;
  final LocationRepository? locationRepository;
  final CategoryRepository? categoryRepository;
  final SupplierRepository? supplierRepository;
  final String? businessId;
  final String? locationId;
  final InventorySortColumn? initialSortColumn;
  final bool? initialSortAscending;
  final void Function(InventorySortColumn column, bool ascending)?
  onSortChanged;
  final String? initialStatusFilter;

  @override
  State<InventoryProductsView> createState() => _InventoryProductsViewState();
}

class _InventoryProductsViewState extends State<InventoryProductsView> {
  void _updateState(VoidCallback fn) => setState(fn);
  bool _isLoading = true;
  String? _errorMessage;
  List<InventoryProductRow> _products = [];
  List<StockLocation> _availableLocations = [];
  Map<String, Map<String, int>> _crossLocationStock = {};


  bool get _isLocationScoped => _currentLocationId.isNotEmpty;

  List<({String locationId, String name, int available})>
  _getOtherLocationsStock(String productId) {
    final currentLocId = _currentLocationId;
    final locMap = _crossLocationStock[productId] ?? {};
    final list = <({String locationId, String name, int available})>[];

    for (final entry in locMap.entries) {
      if (entry.key != currentLocId && entry.value > 0) {
        final loc = _availableLocations.firstWhereOrNull(
          (l) => l.id == entry.key,
        );
        final locName = loc?.name ?? entry.key;
        list.add((
          locationId: entry.key,
          name: locName,
          available: entry.value,
        ));
      }
    }
    return list;
  }

  List<ProductCategory> _loadedCategories = [];
  List<Supplier> _loadedSuppliers = [];
  List<String> _categories = ['All Categories'];
  List<String> _suppliers = ['All Suppliers'];
  List<String> _seasons = ['All Seasons', 'Current Season'];

  String _selectedCategoryId = 'all';
  String _selectedCategory = 'All Categories';
  String _selectedSeason = 'All Seasons';
  String _selectedStatus = 'All Statuses';
  String _selectedSupplierId = 'all';
  String _selectedSupplier = 'All Suppliers';

  InventorySortColumn _sortColumn = InventorySortColumn.dateAdded;
  bool _sortAscending = false;
  int _currentPage = 0;
  static const int _pageSize = 50;

  InventorySortColumn get sortColumn => _sortColumn;
  bool get sortAscending => _sortAscending;
  int get activeFiltersCount => _activeFiltersCount;
  List<InventoryProductRow> get sortedProducts => _sortedProducts;


  int _selectedTabIndex = 0; // 0: Overview, 1: Variants, 2: Activity
  String? _focusedProductId;
  String? get focusedProductId => _focusedProductId;

  final Set<String> _selectedProductIds = {};
  Set<String> get selectedProductIds => _selectedProductIds;

  List<ProductImageItem> _focusedProductMedia = [];
  int _selectedGalleryImageIndex = 0;

  int get _selectedCount => _selectedProductIds.length;
  bool get _allVisibleSelected =>
      _sortedProducts.isNotEmpty &&
      _sortedProducts.every((p) => _selectedProductIds.contains(p.id));
  bool get _anyVisibleSelected =>
      _sortedProducts.any((p) => _selectedProductIds.contains(p.id));
  List<InventoryProductRow> get _selectedProducts =>
      _products.where((p) => _selectedProductIds.contains(p.id)).toList();

  Timer? _refreshTimer;
  bool _backgroundRefreshRunning = false;
  String? _loadedScopeKey;
  int _authorizationContextGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialSortColumn != null) {
      _sortColumn = widget.initialSortColumn!;
    }
    if (widget.initialSortAscending != null) {
      _sortAscending = widget.initialSortAscending!;
    }
    if (widget.initialStatusFilter != null) {
      _selectedStatus = widget.initialStatusFilter!;
    }
    InventoryChangeNotifier.instance.addListener(_handleInventoryChanged);
    SalesChangeNotifier.instance.addListener(_handleInventoryChanged);
    AuthorizationService.instance.addListener(_handleAuthorizationChanged);
    AuthService.instance.addListener(_handleAuthorizationChanged);
    CurrentBusinessService.instance.addListener(_handleLocationChanged);
    RealtimeSyncService.instance.isConnected.addListener(
      _handleRealtimeConnectionChanged,
    );
    RealtimeSyncService.instance.syncToActiveBusiness(
      businessId: widget.businessId,
    );
    _syncFallbackPollingState();
    _loadData();
    _ensureAuthorization();
  }

  @override
  void didUpdateWidget(InventoryProductsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialStatusFilter != oldWidget.initialStatusFilter &&
        widget.initialStatusFilter != null) {
      _selectedStatus = widget.initialStatusFilter!;
    }
    if (widget.locationId != oldWidget.locationId ||
        widget.businessId != oldWidget.businessId) {
      _loadData();
    }
  }


  @override
  void dispose() {
    InventoryChangeNotifier.instance.removeListener(_handleInventoryChanged);
    SalesChangeNotifier.instance.removeListener(_handleInventoryChanged);
    AuthorizationService.instance.removeListener(_handleAuthorizationChanged);
    AuthService.instance.removeListener(_handleAuthorizationChanged);
    CurrentBusinessService.instance.removeListener(_handleLocationChanged);
    RealtimeSyncService.instance.isConnected.removeListener(
      _handleRealtimeConnectionChanged,
    );
    _refreshTimer?.cancel();
    super.dispose();
  }

  int _inventoryLoadToken = 0;
  int _galleryLoadToken = 0;


  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 80),
          child: CircularProgressIndicator(color: Color(0xFFB45309)),
        ),
      );
    }
    if (_errorMessage != null && _products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 16),
              Text(
                'Failed to load inventory data',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadData,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Page Header: Title, Subtitle, and Top Action Buttons
          _buildPageHeader(),
          const SizedBox(height: 16),

          if (_errorMessage != null && _products.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Failed to refresh catalog: $_errorMessage',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF991B1B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('catalog_refresh_error_retry_btn'),
                    onPressed: _loadData,
                    icon: const Icon(Icons.refresh_rounded, size: 14),
                    label: const Text('Retry'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF991B1B),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. Primary Page Grid: Left Content (8 cols) & Select Product (4 cols)
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 1040;
              final hasSelectedProduct =
                  _currentSelectedProduct != null ||
                  (_focusedProductId == null && _selectedCount > 1);

              final leftContent = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildFilterRow(),
                  const SizedBox(height: 16),
                  _buildKpiMetricsGrid(),
                  const SizedBox(height: 16),
                  if (_selectedCount > 0) ...[
                    _buildBulkActionBar(),
                    const SizedBox(height: 12),
                  ],
                  RepaintBoundary(child: _buildProductsTableCard()),
                ],
              );

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasSelectedProduct) ...[
                      Expanded(flex: 8, child: leftContent),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 4,
                        child: RepaintBoundary(
                          child: _buildSelectedProductDrawer(),
                        ),
                      ),
                    ] else ...[
                      Expanded(child: leftContent),
                    ],
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  leftContent,
                  if (hasSelectedProduct) ...[
                    const SizedBox(height: 16),
                    _buildSelectedProductDrawer(),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // 3. Bottom Row: Inventory Insights (8 cols) & Quick Actions (4 cols)
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 1040;
              if (isWide) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 8, child: _buildInventoryInsightsCard()),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: _buildQuickActionsCard()),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildInventoryInsightsCard(),
                  const SizedBox(height: 16),
                  _buildQuickActionsCard(),
                ],
              );
            },
          ),
          const SizedBox(height: 36),
        ],
      ),
    );
  }


  Widget _buildMenuItem(
    IconData icon,
    String label,
    bool isEnabled, {
    bool isDestructive = false,
  }) {
    final color = !isEnabled
        ? const Color(0xFF9CA3AF)
        : (isDestructive ? const Color(0xFFDC2626) : const Color(0xFF374151));

    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 10),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }


  void _handleReplenish(
    InventoryProductRow product, {
    ProductVariant? variant,
  }) {
    final otherLocations = _getOtherLocationsStock(product.id);
    if (otherLocations.isNotEmpty && _isLocationScoped) {
      _showReplenishOptionsDialog(
        product,
        variant: variant,
        otherLocations: otherLocations,
      );
    } else {
      _triggerPurchaseOrderReplenish(product, variant: variant);
    }
  }

  void _triggerPurchaseOrderReplenish(
    InventoryProductRow product, {
    ProductVariant? variant,
  }) {
    final v = variant ?? product.variants.firstOrNull;
    if (widget.onReplenish != null) {
      widget.onReplenish!(
        productId: product.id,
        productName: product.name,
        sku: v?.sku ?? product.sku,
        variantId: v?.id,
        variantName: v?.title,
        supplierId: product.supplierId,
        supplierName: product.supplierName,
        locationId: widget.locationId,
        costPrice: v != null ? (v.costPriceCents ~/ 100) : null,
        available: product.available,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Replenish order requested for ${product.name}${v != null ? " (${v.title})" : ""}',
          ),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
    }
  }

  void _showReplenishOptionsDialog(
    InventoryProductRow product, {
    ProductVariant? variant,
    required List<({String locationId, String name, int available})>
    otherLocations,
  }) {
    final v = variant ?? product.variants.firstOrNull;
    final primaryOther = otherLocations.first;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.sync_alt_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Replenish ${product.name}',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Stock is currently 0 at $_currentLocationName. Choose how you would like to replenish:',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              key: const ValueKey('replenish_option_transfer'),
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                Navigator.of(ctx).pop();
                if (widget.onTransfer != null) {
                  widget.onTransfer!(
                    productId: product.id,
                    productName: product.name,
                    sourceLocationName: primaryOther.name,
                    destinationLocationName: _currentLocationName,
                    sourceLocationId: primaryOther.locationId,
                    destinationLocationId: _currentLocationId,
                    variantId: v?.id,
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Transfer workflow: Source: ${primaryOther.name} → Destination: $_currentLocationName (${primaryOther.available} available)',
                      ),
                      backgroundColor: const Color(0xFF0F766E),
                    ),
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      color: Color(0xFF166534),
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Transfer from ${primaryOther.name}',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Source: ${primaryOther.name} (${primaryOther.available} units) → Destination: $_currentLocationName',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF14532D),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFF166534),
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              key: const ValueKey('replenish_option_po'),
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                Navigator.of(ctx).pop();
                _triggerPurchaseOrderReplenish(product, variant: variant);
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_shopping_cart_rounded,
                      color: Color(0xFF475569),
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Create Purchase Order',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Order from supplier (${product.supplierName ?? 'Primary Supplier'})',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFF94A3B8),
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openLowStockThresholdDialog(InventoryProductRow product) async {
    final repo = widget.productRepository ?? ProductRepository();

    List<ProductVariant> variants = List.of(product.variants);
    if (variants.isEmpty) {
      try {
        final fetched = await repo.getProductVariants(product.id);
        if (fetched.isNotEmpty) {
          variants = fetched;
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('InventoryProductsView', 'Handled exception in ProductRepository', error, stackTrace);
      }
    }

    final initialDefault = product.lowStockThreshold ?? 20;
    final defaultController = TextEditingController(
      text: initialDefault.toString(),
    );

    bool hasOverrides = variants.any((v) => v.lowStockThreshold != null);
    String mode = hasOverrides ? 'per_variant' : 'all';

    final variantControllers = <String, TextEditingController>{};
    for (final v in variants) {
      variantControllers[v.id] = TextEditingController(
        text: v.lowStockThreshold != null ? v.lowStockThreshold.toString() : '',
      );
    }

    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: Color(0xFFD97706),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Low Stock Threshold',
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF111827),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              size: 20,
                              color: Color(0xFF6B7280),
                            ),
                            splashRadius: 16,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            onPressed: () => Navigator.of(dialogCtx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Alert me when available stock reaches:',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('low_stock_threshold_input'),
                        controller: defaultController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: '20',
                          suffixText: 'units',
                          suffixStyle: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF6B7280),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFD1D5DB),
                            ),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (variants.isNotEmpty) ...[
                        Text(
                          'Applies to:',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF374151),
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () => setDialogState(() => mode = 'all'),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Radio<String>(
                                  value: 'all',
                                  groupValue: mode,
                                  activeColor: const Color(0xFF181513),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setDialogState(() => mode = val);
                                    }
                                  },
                                ),
                                Text(
                                  'All variants',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () =>
                              setDialogState(() => mode = 'per_variant'),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Radio<String>(
                                  value: 'per_variant',
                                  groupValue: mode,
                                  activeColor: const Color(0xFF181513),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setDialogState(() => mode = val);
                                    }
                                  },
                                ),
                                Text(
                                  'Configure per variant',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (mode == 'per_variant') ...[
                          const SizedBox(height: 8),
                          Container(
                            constraints: const BoxConstraints(maxHeight: 180),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9FAFB),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: variants.length,
                              separatorBuilder: (context, index) =>
                                  const Divider(height: 12),
                              itemBuilder: (ctx, idx) {
                                final v = variants[idx];
                                return Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        v.title,
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: const Color(0xFF1F2937),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    SizedBox(
                                      width: 80,
                                      height: 34,
                                      child: TextField(
                                        key: ValueKey(
                                          'variant_threshold_${v.id}',
                                        ),
                                        controller: variantControllers[v.id],
                                        keyboardType: TextInputType.number,
                                        style: GoogleFonts.inter(fontSize: 12),
                                        decoration: InputDecoration(
                                          hintText:
                                              defaultController.text
                                                  .trim()
                                                  .isNotEmpty
                                              ? defaultController.text.trim()
                                              : 'Inherit',
                                          hintStyle: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            color: const Color(0xFF9CA3AF),
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 8,
                                              ),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.of(dialogCtx).pop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF374151),
                              side: const BorderSide(color: Color(0xFFD1D5DB)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            key: const ValueKey('save_threshold_btn'),
                            onPressed: () async {
                              final rawDef = defaultController.text.trim();
                              final defVal = int.tryParse(rawDef);
                              if (defVal == null || defVal < 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Please enter a valid threshold (0 or greater).',
                                    ),
                                    backgroundColor: Color(0xFFDC2626),
                                  ),
                                );
                                return;
                              }

                              final overrides = <Map<String, dynamic>>[];
                              if (mode == 'per_variant') {
                                for (final v in variants) {
                                  final raw =
                                      variantControllers[v.id]?.text.trim() ??
                                      '';
                                  final val = raw.isEmpty
                                      ? null
                                      : int.tryParse(raw);
                                  if (val != null && val < 0) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Variant threshold for ${v.title} must be 0 or greater.',
                                        ),
                                        backgroundColor: const Color(
                                          0xFFDC2626,
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  overrides.add({
                                    'variant_id': v.id,
                                    'threshold': val,
                                  });
                                }
                              }

                              try {
                                await repo.saveLowStockThresholds(
                                  productId: product.id,
                                  defaultThreshold: defVal,
                                  mode: mode,
                                  overrides: overrides,
                                  businessId: widget.businessId,
                                );

                                if (mounted) {
                                  // Update local in-memory product immediately for UI reactivity
                                  final index = _products.indexWhere(
                                    (p) => p.id == product.id,
                                  );
                                  if (index != -1) {
                                    final existing = _products[index];
                                    final updatedEffective =
                                        ProductInventorySummary.resolveEffectiveThreshold(
                                          productThreshold: defVal,
                                        );
                                    final updatedStockStatus =
                                        ProductInventorySummary.resolveStockStatus(
                                          availableQty: existing.available,
                                          effectiveThreshold: updatedEffective,
                                          trackStockLevels:
                                              existing.trackStockLevels,
                                        );
                                    final updatedStatusType =
                                        updatedStockStatus ==
                                            StockStatus.lowStock
                                        ? InventoryProductStatusType.lowStock
                                        : (updatedStockStatus ==
                                                  StockStatus.outOfStock
                                              ? InventoryProductStatusType
                                                    .outOfStock
                                              : InventoryProductStatusType
                                                    .healthy);
                                    _products[index] = InventoryProductRow(
                                      id: existing.id,
                                      name: existing.name,
                                      sku: existing.sku,
                                      categoryName: existing.categoryName,
                                      supplierName: existing.supplierName,
                                      supplierId: existing.supplierId,
                                      imagePath: existing.imagePath,
                                      variantsCount: existing.variantsCount,
                                      available: existing.available,
                                      committed: existing.committed,
                                      incoming: existing.incoming,
                                      sales30d: existing.sales30d,
                                      sellThroughPct: existing.sellThroughPct,
                                      status:
                                          updatedStatusType ==
                                              InventoryProductStatusType
                                                  .lowStock
                                          ? 'Low Stock'
                                          : existing.status,
                                      statusType: updatedStatusType,
                                      productStatus: existing.productStatus,
                                      variants: variants.map((v) {
                                        if (mode == 'all') {
                                          return v.copyWith(
                                            clearLowStockThreshold: true,
                                          );
                                        } else {
                                          final match = overrides.firstWhere(
                                            (o) => o['variant_id'] == v.id,
                                            orElse: () => <String, dynamic>{},
                                          );
                                          if (match.isNotEmpty &&
                                              match.containsKey('threshold')) {
                                            final t =
                                                match['threshold'] as int?;
                                            return t == null
                                                ? v.copyWith(
                                                    clearLowStockThreshold:
                                                        true,
                                                  )
                                                : v.copyWith(
                                                    lowStockThreshold: t,
                                                  );
                                          }
                                          return v;
                                        }
                                      }).toList(),
                                      lowStockThreshold: defVal,
                                      trackStockLevels:
                                          existing.trackStockLevels,
                                      isSelected: existing.isSelected,
                                    );
                                  }

                                  if (dialogCtx.mounted) {
                                    Navigator.of(dialogCtx).pop();
                                  }
                                  if (mounted) {
                                    setState(() {});
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Low stock threshold saved successfully.',
                                        ),
                                        backgroundColor: Color(0xFF15803D),
                                      ),
                                    );
                                    unawaited(_loadData());
                                  }
                                }
                              } catch (e) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Failed to save threshold: $e',
                                      ),
                                      backgroundColor: const Color(0xFFDC2626),
                                    ),
                                  );
                                }
                              }
                            },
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
                            ),
                            child: const Text('Save Threshold'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }


}


