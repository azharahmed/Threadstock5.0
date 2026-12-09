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

class InventoryProductRow {
  InventoryProductRow({
    required this.id,
    required this.name,
    required this.sku,
    this.categoryName,
    this.categoryId,
    this.season,
    this.createdAt,
    this.updatedAt,
    this.supplierName,
    this.supplierId,
    required this.imagePath,
    required this.variantsCount,
    required this.available,
    required this.committed,
    required this.incoming,
    required this.sales30d,
    required this.sellThroughPct,
    required this.status,
    required this.statusType,
    this.productStatus = 'active',
    this.variants = const [],
    this.lowStockThreshold,
    this.trackStockLevels = true,
    this.isSelected = false,
  });

  final String id;
  final String name;
  final String sku;
  final String? categoryName;
  final String? categoryId;
  final String? season;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? supplierName;
  final String? supplierId;
  final String imagePath;
  final int variantsCount;
  final int available;
  final int committed;
  final int incoming;
  final int sales30d;
  final int sellThroughPct;
  final String status;
  final InventoryProductStatusType statusType;
  final String productStatus;
  final List<ProductVariant> variants;
  final int? lowStockThreshold;
  final bool trackStockLevels;
  bool isSelected;

  bool get isDraft =>
      productStatus.toLowerCase() == 'draft' ||
      statusType == InventoryProductStatusType.draft ||
      status.toLowerCase() == 'draft';

  bool get isArchived =>
      productStatus.toLowerCase() == 'archived' ||
      status.toLowerCase() == 'archived';
}

enum InventoryProductStatusType {
  healthy,
  lowStock,
  outOfStock,
  trackingDisabled,
  draft,
}

enum InventorySortColumn {
  dateAdded,
  product,
  variants,
  available,
  incoming,
  sales30d,
  sellThrough,
  status,
  lastUpdated,
}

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
  bool _isLoading = true;
  String? _errorMessage;
  List<InventoryProductRow> _products = [];
  List<StockLocation> _availableLocations = [];
  Map<String, Map<String, int>> _crossLocationStock = {};

  String get _currentLocationId {
    final inventoryScope =
        CurrentBusinessService.instance.currentInventoryLocationId;
    final rawLoc =
        widget.locationId ??
        (inventoryScope != 'all' && inventoryScope.isNotEmpty
            ? inventoryScope
            : (CurrentBusinessService.instance.currentLocationId ?? 'all'));
    return (rawLoc == 'all' || rawLoc == 'All Locations' || rawLoc == 'none')
        ? ''
        : rawLoc;
  }

  String get _currentLocationName {
    final locId = _currentLocationId;
    if (locId.isEmpty) {
      return 'All Locations';
    }
    final loc = _availableLocations.firstWhereOrNull((l) => l.id == locId);
    return loc?.name ?? 'selected location';
  }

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

  int get _activeFiltersCount {
    int count = 0;
    if (_selectedCategoryId != 'all' || _selectedCategory != 'All Categories')
      count++;
    if (_selectedSupplierId != 'all' || _selectedSupplier != 'All Suppliers')
      count++;
    if (_selectedStatus != 'All Statuses') count++;
    if (_selectedSeason != 'All Seasons') count++;
    return count;
  }

  void _clearFilters() {
    setState(() {
      _selectedCategoryId = 'all';
      _selectedCategory = 'All Categories';
      _selectedSupplierId = 'all';
      _selectedSupplier = 'All Suppliers';
      _selectedStatus = 'All Statuses';
      _selectedSeason = 'All Seasons';
    });
  }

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

  void _handleLocationChanged() {
    if (mounted) {
      _loadData();
    }
  }

  void _handleAuthorizationChanged() {
    if (mounted) {
      _authorizationContextGeneration++;
      _loadData();
    }
  }

  void _ensureAuthorization() {
    final bizId =
        widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (bizId != null &&
        bizId.isNotEmpty &&
        !bizId.startsWith('test') &&
        !bizId.startsWith('biz_test')) {
      AuthorizationService.instance.refreshAuthorization(businessId: bizId);
    }
  }

  void _handleInventoryChanged() {
    if (mounted) {
      _loadData();
    }
  }

  SupabaseClient? get _supabaseClient {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  void _handleRealtimeConnectionChanged() {
    if (!mounted) return;
    _syncFallbackPollingState();
  }

  /// Uses debounced Supabase Realtime as the primary sync channel.
  /// Only engages a 30-second fallback poll when Realtime is not connected.
  void _syncFallbackPollingState() {
    if (RealtimeSyncService.instance.isConnected.value) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      return;
    }
    if (_refreshTimer != null) return;
    if (_supabaseClient == null) return;
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!mounted ||
          RealtimeSyncService.instance.isConnected.value ||
          _backgroundRefreshRunning ||
          _isLoading ||
          !TickerMode.of(context) ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent == false) return;
      _backgroundRefreshRunning = true;
      try {
        await _loadData(background: true);
      } finally {
        _backgroundRefreshRunning = false;
      }
    });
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

  Future<void> _loadData({bool background = false}) async {
    final loadToken = ++_inventoryLoadToken;
    final loadGeneration = CurrentBusinessService.instance.locationGeneration;
    final authGeneration = AuthService.authGeneration;
    final authUserId = AuthService.instance.currentUser?.id;
    final authorizationContextGeneration = _authorizationContextGeneration;
    final targetBizId =
      widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;
    final inventoryScope =
      CurrentBusinessService.instance.currentInventoryLocationId;
    final rawLoc =
      widget.locationId ??
      (inventoryScope != 'all' && inventoryScope.isNotEmpty
        ? inventoryScope
        : (CurrentBusinessService.instance.currentLocationId ?? 'all'));
    if (inventoryScope == 'none' || rawLoc == 'none') {
      setState(() {
        _products = [];
        _availableLocations = [];
        _crossLocationStock = {};
        _categories = ['All Categories'];
        _suppliers = ['All Suppliers'];
        _loadedCategories = [];
        _loadedSuppliers = [];
        _selectedProductIds.clear();
        _focusedProductId = null;
        _focusedProductMedia = [];
        _loadedScopeKey = null;
        _isLoading = false;
        _errorMessage = 'Select an assigned location to view inventory.';
      });
      return;
    }
    final targetLocationId =
      (rawLoc == 'all' || rawLoc == 'All Locations' || rawLoc == 'none')
      ? null
      : rawLoc;
    final scopeKey =
      '$targetBizId|$targetLocationId|$authGeneration|$authUserId|$authorizationContextGeneration';
    final contextChanged =
      _loadedScopeKey != null && _loadedScopeKey != scopeKey;
    setState(() {
      _isLoading = !background || contextChanged;
      _errorMessage = null;
      if (contextChanged) {
      _products = [];
      _focusedProductId = null;
      _focusedProductMedia = [];
      _selectedProductIds.clear();
      _crossLocationStock = {};
      }
    });
    try {
      final productRepo = widget.productRepository ?? ProductRepository();
      final inventoryRepo = widget.inventoryRepository ?? InventoryRepository();
      final categoryRepo = widget.categoryRepository ?? CategoryRepository();
      final supplierRepo = widget.supplierRepository ?? SupplierRepository();
      final locationRepo = widget.locationRepository ?? LocationRepository();

      final products = await productRepo.getProducts(businessId: targetBizId);
      final categories = await categoryRepo.getCategories(
        businessId: targetBizId,
      );
      final suppliers = await supplierRepo.getSuppliers(
        businessId: targetBizId,
      );
      final locations = await locationRepo.getLocations(
        businessId: targetBizId,
      );

      final summaries = await inventoryRepo.getProductInventorySummaries(
        businessId: targetBizId,
        locationId: targetLocationId,
        preloadedProducts: products,
      );
      final crossLocStock = await inventoryRepo.getCrossLocationStock(
        businessId: targetBizId,
        preloadedProducts: products,
      );

      final categoryMap = {for (var c in categories) c.id: c.name};
      final supplierMap = {for (var s in suppliers) s.id: s.name};

      final productImages = <String, String>{};
      try {
        final productIds = products.map((p) => p.id).toList();
        if (productIds.isNotEmpty) {
          SupabaseClient? sb;
          try {
            sb = Supabase.instance.client;
          } catch (error, stackTrace) {
            AppLogger.swallowed('InventoryProductsView', 'Handled exception in LocationRepository', error, stackTrace);
          }
          if (sb != null) {
            const chunkSize = 50;
            for (var i = 0; i < productIds.length; i += chunkSize) {
              final chunk = productIds.sublist(
                i,
                i + chunkSize > productIds.length
                    ? productIds.length
                    : i + chunkSize,
              );
              var mediaQuery = sb
                  .from('product_media')
                  .select('product_id, storage_path, is_primary')
                  .inFilter('product_id', chunk);
              if (targetBizId != null && targetBizId.isNotEmpty) {
                mediaQuery = mediaQuery.eq('business_id', targetBizId);
              }
              final mediaRows = await mediaQuery.order(
                'is_primary',
                ascending: false,
              );
              for (final row in mediaRows as List) {
                final pid = row['product_id'] as String?;
                final sp = row['storage_path'] as String?;
                if (pid != null &&
                    sp != null &&
                    !productImages.containsKey(pid)) {
                  productImages[pid] = sb.storage
                      .from('product-media')
                      .getPublicUrl(sp);
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[InventoryProductsView] media lookup fallback: $e');
      }

      final rows = <InventoryProductRow>[];
      for (int i = 0; i < products.length; i++) {
        final p = products[i];
        final summary = summaries[p.id];
        final catName = p.categoryId != null ? categoryMap[p.categoryId] : null;
        final supName = p.supplierId != null ? supplierMap[p.supplierId] : null;

        String imgPath = productImages[p.id] ?? '';
        if (imgPath.isEmpty) {
          final fallbackMedia = ProductMediaRepository.instance
              .getMediaForProduct(p.id, businessId: targetBizId);
          if (fallbackMedia.isNotEmpty) {
            imgPath =
                fallbackMedia.first.remoteUrl ??
                fallbackMedia.first.storagePath ??
                '';
          }
        }

        final variantCount = summary?.variantCount ?? 0;
        final available = summary?.availableQty ?? 0;
        final committed = summary?.committedQty ?? 0;
        final sales30d = summary?.sales30d ?? 0;
        final totalUnits = sales30d + available;
        final sellThroughPct = totalUnits > 0
            ? ((sales30d / totalUnits) * 100).round()
            : 0;
        final trackStock = summary?.trackStockLevels ?? p.trackStockLevels;
        final threshold = summary?.variants.length == 1
            ? ProductInventorySummary.resolveEffectiveThreshold(
                variantThreshold: summary!.variants.first.lowStockThreshold,
                productThreshold:
                    summary.lowStockThreshold ?? p.lowStockThreshold,
              )
            : (summary?.lowStockThreshold ?? p.lowStockThreshold);

        final isDraft = p.isDraft;
        InventoryProductStatusType statusType;
        String statusLabel;

        if (isDraft) {
          statusType = InventoryProductStatusType.draft;
          statusLabel = 'Draft';
        } else {
          final stockStatus = ProductInventorySummary.resolveStockStatus(
            availableQty: available,
            effectiveThreshold: threshold,
            trackStockLevels: trackStock,
          );
          switch (stockStatus) {
            case StockStatus.trackingDisabled:
              statusType = InventoryProductStatusType.trackingDisabled;
              statusLabel = 'Tracking Disabled';
              break;
            case StockStatus.outOfStock:
              statusType = InventoryProductStatusType.outOfStock;
              statusLabel = 'Out of Stock';
              break;
            case StockStatus.lowStock:
              statusType = InventoryProductStatusType.lowStock;
              statusLabel = 'Low Stock';
              break;
            case StockStatus.inStock:
              statusType = InventoryProductStatusType.healthy;
              statusLabel = 'In Stock';
              break;
          }
        }

        String? pSeason;
        for (final tag in p.tags) {
          if (tag.toLowerCase().startsWith('season:')) {
            pSeason = tag.substring(7).trim();
            break;
          } else if (tag.toLowerCase().contains('season') ||
              tag.toLowerCase().contains('summer') ||
              tag.toLowerCase().contains('winter') ||
              tag.toLowerCase().contains('spring') ||
              tag.toLowerCase().contains('autumn') ||
              tag.toLowerCase().contains('fall') ||
              tag.toLowerCase().startsWith('ss') ||
              tag.toLowerCase().startsWith('fw')) {
            pSeason = tag;
            break;
          }
        }

        rows.add(
          InventoryProductRow(
            id: p.id,
            name: p.name,
            sku:
                summary != null &&
                    summary.variants.isNotEmpty &&
                    summary.variants.first.sku.isNotEmpty
                ? summary.variants.first.sku
                : (p.id.length >= 8
                      ? p.id.substring(0, 8).toUpperCase()
                      : p.id.toUpperCase()),
            categoryName:
                catName ?? (p.tags.isNotEmpty ? p.tags.first : 'General'),
            categoryId: p.categoryId,
            season: pSeason,
            createdAt: p.createdAt,
            updatedAt: p.updatedAt,
            supplierName: supName,
            supplierId: p.supplierId,
            imagePath: imgPath,
            variantsCount: variantCount,
            available: available,
            committed: committed,
            incoming: 0,
            sales30d: sales30d,
            sellThroughPct: sellThroughPct,
            status: statusLabel,
            statusType: statusType,
            productStatus: p.status,
            variants: summary?.variants ?? [],
            lowStockThreshold: threshold,
            trackStockLevels: trackStock,
            isSelected: false,
          ),
        );
      }

      if (mounted &&
          loadToken == _inventoryLoadToken &&
          loadGeneration ==
            CurrentBusinessService.instance.locationGeneration &&
          authGeneration == AuthService.authGeneration &&
          authUserId == AuthService.instance.currentUser?.id &&
          authorizationContextGeneration == _authorizationContextGeneration) {
        final discoveredSeasons = <String>{};
        for (final r in rows) {
          if (r.season != null && r.season!.trim().isNotEmpty) {
            discoveredSeasons.add(r.season!.trim());
          }
        }
        final seasonList = ['All Seasons', ...discoveredSeasons];
        if (seasonList.length == 1) {
          seasonList.add('Current Season');
        }

        setState(() {
          _products = rows;
          _availableLocations = locations;
          _crossLocationStock = crossLocStock;
          _loadedCategories = categories;
          _loadedSuppliers = suppliers;
          _categories = ['All Categories', ...categories.map((c) => c.name)];
          _suppliers = ['All Suppliers', ...suppliers.map((s) => s.name)];
          _seasons = seasonList;
          if (!_categories.contains(_selectedCategory)) {
            _selectedCategory = 'All Categories';
            _selectedCategoryId = 'all';
          }
          if (!_suppliers.contains(_selectedSupplier)) {
            _selectedSupplier = 'All Suppliers';
            _selectedSupplierId = 'all';
          }
          if (!_seasons.contains(_selectedSeason)) {
            _selectedSeason = 'All Seasons';
          }
          if (_focusedProductId != null &&
              !rows.any((r) => r.id == _focusedProductId)) {
            _focusedProductId = null;
          }
          _selectedProductIds.removeWhere((id) => !rows.any((r) => r.id == id));
          for (final r in rows) {
            r.isSelected = _selectedProductIds.contains(r.id);
          }
          _isLoading = false;
        });
        _loadedScopeKey = scopeKey;
      }
    } catch (e) {
      debugPrint(
        '[InventoryProductsView] Error loading inventory products: $e',
      );
      if (mounted && loadToken == _inventoryLoadToken) {
        if (loadGeneration !=
                CurrentBusinessService.instance.locationGeneration ||
            authGeneration != AuthService.authGeneration ||
            authUserId != AuthService.instance.currentUser?.id ||
            authorizationContextGeneration !=
                _authorizationContextGeneration) {
          return;
        }
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  List<InventoryProductRow> get _filteredProducts {
    return _products.where((p) {
      // 1. Category Filter (Exact category ID preferred, fallback to display name)
      if (_selectedCategoryId != 'all') {
        if (p.categoryId != _selectedCategoryId) return false;
      } else if (_selectedCategory != 'All Categories') {
        if (p.categoryName != _selectedCategory) return false;
      }

      // 2. Supplier Filter (Exact supplier ID preferred, fallback to display name)
      if (_selectedSupplierId != 'all') {
        if (p.supplierId != _selectedSupplierId) return false;
      } else if (_selectedSupplier != 'All Suppliers') {
        if (p.supplierName != _selectedSupplier) return false;
      }

      // 3. Season Filter
      if (_selectedSeason != 'All Seasons') {
        if (_selectedSeason == 'Current Season') {
          final s = p.season?.toLowerCase() ?? '';
          if (!s.contains('current') && s.isEmpty) return false;
        } else {
          final s = p.season?.toLowerCase() ?? '';
          if (s != _selectedSeason.toLowerCase()) return false;
        }
      }

      // 4. Stock Status Filter
      if (_selectedStatus != 'All Statuses') {
        if ((_selectedStatus == 'Healthy' || _selectedStatus == 'In Stock') &&
            p.statusType != InventoryProductStatusType.healthy) {
          return false;
        }
        if (_selectedStatus == 'Low Stock' &&
            p.statusType != InventoryProductStatusType.lowStock) {
          return false;
        }
        if (_selectedStatus == 'Out of Stock' &&
            p.statusType != InventoryProductStatusType.outOfStock) {
          return false;
        }
        if (_selectedStatus == 'Draft' &&
            !p.isDraft &&
            p.statusType != InventoryProductStatusType.draft) {
          return false;
        }
        if (_selectedStatus == 'Archived' && !p.isArchived) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  List<InventoryProductRow> get _sortedProducts {
    final list = List<InventoryProductRow>.from(_filteredProducts);
    list.sort((a, b) {
      int cmp = 0;
      switch (_sortColumn) {
        case InventorySortColumn.dateAdded:
          final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          cmp = aDate.compareTo(bDate);
          break;
        case InventorySortColumn.product:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case InventorySortColumn.variants:
          cmp = a.variantsCount.compareTo(b.variantsCount);
          break;
        case InventorySortColumn.available:
          cmp = a.available.compareTo(b.available);
          break;
        case InventorySortColumn.incoming:
          cmp = a.incoming.compareTo(b.incoming);
          break;
        case InventorySortColumn.sales30d:
          cmp = a.sales30d.compareTo(b.sales30d);
          break;
        case InventorySortColumn.sellThrough:
          cmp = a.sellThroughPct.compareTo(b.sellThroughPct);
          break;
        case InventorySortColumn.status:
          cmp = a.status.toLowerCase().compareTo(b.status.toLowerCase());
          break;
        case InventorySortColumn.lastUpdated:
          final aDate =
              a.updatedAt ??
              a.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bDate =
              b.updatedAt ??
              b.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0);
          cmp = aDate.compareTo(bDate);
          break;
      }
      return _sortAscending ? cmp : -cmp;
    });
    return list;
  }

  void _toggleSort(InventorySortColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending =
            (column == InventorySortColumn.product ||
            column == InventorySortColumn.status);
      }
    });
    widget.onSortChanged?.call(_sortColumn, _sortAscending);
  }

  InventoryProductRow? get _currentSelectedProduct {
    if (_focusedProductId == null) return null;
    return _sortedProducts.where((p) => p.id == _focusedProductId).firstOrNull;
  }

  void _showFiltersModal() {
    String tempCategory = _selectedCategory;
    String tempSupplier = _selectedSupplier;
    String tempStatus = _selectedStatus;
    String tempSeason = _selectedSeason;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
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
                                  Icons.filter_list_rounded,
                                  size: 18,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Filter Products',
                                style: GoogleFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                tempCategory = 'All Categories';
                                tempSupplier = 'All Suppliers';
                                tempStatus = 'All Statuses';
                                tempSeason = 'All Seasons';
                              });
                              _clearFilters();
                            },
                            child: Text(
                              'Reset All',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF991B1B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _buildModalDropdown(
                        label: 'Category',
                        value: tempCategory,
                        items: _categories,
                        onChanged: (val) => setModalState(
                          () => tempCategory = val ?? 'All Categories',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Supplier',
                        value: tempSupplier,
                        items: _suppliers,
                        onChanged: (val) => setModalState(
                          () => tempSupplier = val ?? 'All Suppliers',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Stock Health Status',
                        value: tempStatus,
                        items: const [
                          'All Statuses',
                          'Healthy',
                          'Low Stock',
                          'Out of Stock',
                          'Draft',
                          'Archived',
                        ],
                        onChanged: (val) => setModalState(
                          () => tempStatus = val ?? 'All Statuses',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Season',
                        value: tempSeason,
                        items: _seasons,
                        onChanged: (val) => setModalState(
                          () => tempSeason = val ?? 'All Seasons',
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4B5563),
                              side: const BorderSide(color: Color(0xFFD1D5DB)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                              setState(() {
                                _selectedCategory = tempCategory;
                                _selectedCategoryId =
                                    (tempCategory != 'All Categories')
                                    ? _loadedCategories
                                          .firstWhere(
                                            (c) => c.name == tempCategory,
                                            orElse: () => ProductCategory(
                                              id: 'all',
                                              name: '',
                                              businessId: '',
                                            ),
                                          )
                                          .id
                                    : 'all';
                                _selectedSupplier = tempSupplier;
                                _selectedSupplierId =
                                    (tempSupplier != 'All Suppliers')
                                    ? _loadedSuppliers
                                          .firstWhere(
                                            (s) => s.name == tempSupplier,
                                            orElse: () => Supplier(
                                              id: 'all',
                                              name: '',
                                              businessId: '',
                                            ),
                                          )
                                          .id
                                    : 'all';
                                _selectedStatus = tempStatus;
                                _selectedSeason = tempSeason;
                              });
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF181513),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                            ),
                            child: const Text('Apply Filters'),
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

  Widget _buildModalDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: items.contains(value) ? value : items.first,
          decoration: InputDecoration(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
          items: items
              .map(
                (i) => DropdownMenuItem(
                  value: i,
                  child: Text(i, style: GoogleFonts.inter(fontSize: 13)),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }

  void _showAiProductInsightsModal() {
    final totalUnits = _products.fold<int>(0, (sum, p) => sum + p.available);
    final totalSales30d = _products.fold<int>(0, (sum, p) => sum + p.sales30d);
    final publishedItems = _products.where((p) => !p.isDraft).toList();
    final lowStockItems = publishedItems
        .where((p) => p.statusType == InventoryProductStatusType.lowStock)
        .toList();
    final outOfStockItems = publishedItems
        .where((p) => p.statusType == InventoryProductStatusType.outOfStock)
        .toList();
    final sortedBySales = publishedItems.toList()
      ..sort((a, b) => b.sales30d.compareTo(a.sales30d));
    final fastMoving = sortedBySales.take(3).toList();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE5DACD)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 22,
                            color: Color(0xFFD97706),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'AI Inventory Intelligence',
                                style: GoogleFonts.inter(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Stock run-rate, velocity metrics & rebalancing insights',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          icon: const Icon(Icons.close, size: 20),
                          color: const Color(0xFF9CA3AF),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: 'Total Available',
                            value: '$totalUnits units',
                            subtitle: '${_products.length} SKU lines',
                            icon: Icons.inventory_2_outlined,
                            iconColor: const Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: '30-Day Velocity',
                            value: '$totalSales30d sold',
                            subtitle:
                                '${(totalSales30d / 30).toStringAsFixed(1)} units/day avg',
                            icon: Icons.trending_up_rounded,
                            iconColor: const Color(0xFF16A34A),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: 'Stock Health Alerts',
                            value:
                                '${lowStockItems.length + outOfStockItems.length} items',
                            subtitle:
                                '${lowStockItems.length} low · ${outOfStockItems.length} out',
                            icon: Icons.warning_amber_rounded,
                            iconColor: const Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Fast-Moving Stock & Run-Rate',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (fastMoving.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Text(
                          'No sales run-rate recorded yet. Insights update automatically as orders flow through POS or e-commerce channels.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      )
                    else
                      for (final prod in fastMoving) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(
                                  Icons.bolt_rounded,
                                  size: 18,
                                  color: Color(0xFFD97706),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      prod.name,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF92400E),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Run-rate: ${prod.sales30d} units / 30d (${(prod.sales30d / 30).toStringAsFixed(1)} units/day) · ${prod.available} on hand (~${prod.sales30d > 0 ? (prod.available / (prod.sales30d / 30)).toStringAsFixed(1) : '∞'} days supply)',
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.recommend_rounded,
                            size: 20,
                            color: Color(0xFF16A34A),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AI Rebalancing Recommendation',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF15803D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lowStockItems.isNotEmpty
                                      ? 'Recommend initiating an inbound stock transfer for ${lowStockItems.first.name} from an upstream facility to replenish safety margins before run-out.'
                                      : 'Inventory velocity is balanced across catalog lines. Runways are healthy at current turnover rates.',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: const Color(0xFF166534),
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FilledButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF181513),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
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
      },
    );
  }

  Widget _buildInsightKpiCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B7280),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _generateInventoryReport() async {
    final selected = _products
        .where((p) => p.isSelected || _selectedProductIds.contains(p.id))
        .toList();
    final targetProducts = selected.isNotEmpty ? selected : _filteredProducts;

    if (targetProducts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No products available to export.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF991B1B),
        ),
      );
      return;
    }

    final StringBuffer csv = StringBuffer();
    csv.writeln(
      'Product Name,SKU,Category,Supplier,Available,Committed,Incoming,Sales 30D,Sell-Through %,Status,Location',
    );
    for (final p in targetProducts) {
      final cleanName = p.name.replaceAll('"', '""');
      final cleanSku = p.sku.replaceAll('"', '""');
      final cleanCat = (p.categoryName ?? '').replaceAll('"', '""');
      final cleanSup = (p.supplierName ?? '').replaceAll('"', '""');
      final loc = widget.locationId ?? 'Primary Facility';
      csv.writeln(
        '"$cleanName","$cleanSku","$cleanCat","$cleanSup",${p.available},${p.committed},${p.incoming},${p.sales30d},${p.sellThroughPct}%,"${p.status}","$loc"',
      );
    }

    final filename =
        'inventory_report_${DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first}.csv';
    final bytes = Uint8List.fromList(utf8.encode(csv.toString()));

    try {
      final xFile = XFile.fromData(bytes, name: filename, mimeType: 'text/csv');
      await Share.shareXFiles(
        [xFile],
        text: 'ThreadStock Inventory Export (${targetProducts.length} items)',
        subject: 'ThreadStock Inventory Report',
      );
    } catch (e) {
      debugPrint('Share CSV failed: $e');
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported inventory report with ${targetProducts.length} products.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF15803D),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _showBulkUpdateModal() async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Action requires "inventory.manage" permission.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF991B1B),
        ),
      );
      return;
    }

    final selected = _products.where((p) => p.isSelected).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Select at least one product using the table checkboxes to perform a bulk update.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF181512),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    String? selectedCategoryName;
    int? lowStockThreshold;
    bool? trackStockLevels;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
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
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFBF4EB),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.edit_note_rounded,
                              size: 20,
                              color: Color(0xFFB45309),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Bulk Update Products',
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Updating ${selected.length} selected items',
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
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: Color(0xFFB45309),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Physical inventory counts cannot be mutated directly through bulk updates. Use Adjust Stock or Transfers to modify physical quantities.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF92400E),
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Set Category',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: selectedCategoryName,
                        hint: Text(
                          'Keep existing category',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF9CA3AF),
                          ),
                        ),
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Keep existing category'),
                          ),
                          ..._categories
                              .where((c) => c != 'All Categories')
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              ),
                        ],
                        onChanged: (val) =>
                            setModalState(() => selectedCategoryName = val),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Low Stock Threshold',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: 'e.g. 10 (Leave empty to keep existing)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onChanged: (val) {
                          final parsed = int.tryParse(val.trim());
                          setModalState(() => lowStockThreshold = parsed);
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            'Enable Stock Tracking',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF374151),
                            ),
                          ),
                          const Spacer(),
                          DropdownButton<bool?>(
                            value: trackStockLevels,
                            underline: const SizedBox(),
                            items: const [
                              DropdownMenuItem(
                                value: null,
                                child: Text('Keep existing'),
                              ),
                              DropdownMenuItem(
                                value: true,
                                child: Text('Enabled'),
                              ),
                              DropdownMenuItem(
                                value: false,
                                child: Text('Disabled'),
                              ),
                            ],
                            onChanged: (val) =>
                                setModalState(() => trackStockLevels = val),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: isSaving
                                ? null
                                : () => Navigator.of(dialogContext).pop(),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: isSaving
                                ? null
                                : () async {
                                    final nav = Navigator.of(dialogContext);
                                    final messenger = ScaffoldMessenger.of(
                                      this.context,
                                    );
                                    setModalState(() => isSaving = true);
                                    final repo =
                                        widget.productRepository ??
                                        ProductRepository(
                                          client: Supabase.instance.client,
                                        );

                                    String? targetCatId;
                                    if (selectedCategoryName != null) {
                                      final match = _loadedCategories
                                          .where(
                                            (c) =>
                                                c.name == selectedCategoryName,
                                          )
                                          .firstOrNull;
                                      targetCatId = match?.id;
                                    }

                                    int failedCount = 0;
                                    for (final prodRow in selected) {
                                      try {
                                        final fullProd = await repo.getProduct(
                                          prodRow.id,
                                        );
                                        if (fullProd != null) {
                                          final updated = fullProd.copyWith(
                                            categoryId:
                                                targetCatId ??
                                                fullProd.categoryId,
                                            lowStockThreshold:
                                                lowStockThreshold ??
                                                fullProd.lowStockThreshold,
                                            trackStockLevels:
                                                trackStockLevels ??
                                                fullProd.trackStockLevels,
                                          );
                                          await repo.updateProduct(updated);
                                        }
                                      } catch (e) {
                                        failedCount++;
                                        debugPrint(
                                          'Failed to bulk update product ${prodRow.id}: $e',
                                        );
                                      }
                                    }

                                    nav.pop();
                                    if (mounted) {
                                      if (failedCount == 0) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Successfully updated ${selected.length} products.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFF15803D,
                                            ),
                                          ),
                                        );
                                      } else if (failedCount == selected.length) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Failed to update all ${selected.length} products.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFFDC2626,
                                            ),
                                          ),
                                        );
                                      } else {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Updated ${selected.length - failedCount} products; $failedCount updates failed.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFFB45309,
                                            ),
                                          ),
                                        );
                                      }
                                      _loadData();
                                    }
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF181513),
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
                                : Text('Apply Updates (${selected.length})'),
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
                  _buildProductsTableCard(),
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
                        child: _buildSelectedProductDrawer(),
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

  // 1. Page Header
  Widget _buildPageHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 1000;
        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Inventory', style: ThreadStockTypography.pageTitle(context)),
            const SizedBox(height: 3),
            Builder(
              builder: (context) {
                final inventoryScope =
                    CurrentBusinessService.instance.currentInventoryLocationId;
                final rawLoc =
                    widget.locationId ??
                    (inventoryScope != 'all' && inventoryScope.isNotEmpty
                        ? inventoryScope
                        : (CurrentBusinessService.instance.currentLocationId ??
                              'all'));
                final isAll =
                    rawLoc == 'all' ||
                    rawLoc == 'All Locations' ||
                    rawLoc == 'none';
                String locName = 'all active locations';
                if (!isAll) {
                  final match = _availableLocations
                      .where((l) => l.id == rawLoc)
                      .firstOrNull;
                  if (match != null) {
                    locName =
                        (match.city != null && match.city!.trim().isNotEmpty)
                        ? '${match.name} · ${match.city!.trim()}'
                        : match.name;
                  } else {
                    locName = 'selected location';
                  }
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 13,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        isAll
                            ? 'Viewing inventory across all active locations'
                            : 'Viewing inventory at $locName',
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        );

        final actionButtons = <Widget>[
          if (widget.onStockHistory != null)
            OutlinedButton.icon(
              onPressed:
                  AuthorizationService.instance.can('inventory.view')
                  ? widget.onStockHistory
                  : null,
              icon: const Icon(Icons.history_rounded, size: 15),
              label: const Text('Stock History'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (widget.onDamagedStock != null &&
              AuthorizationService.instance.can('inventory.adjust'))
            OutlinedButton.icon(
              onPressed: widget.onDamagedStock,
              icon: const Icon(
                Icons.warning_amber_rounded,
                size: 15,
                color: Color(0xFFDC2626),
              ),
              label: const Text('Damaged Stock'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF991B1B),
                side: const BorderSide(color: Color(0xFFFECACA)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (widget.onAgeingReport != null &&
              AuthorizationService.instance.can('inventory.view'))
            OutlinedButton.icon(
              onPressed: widget.onAgeingReport,
              icon: const Icon(
                Icons.hourglass_bottom_rounded,
                size: 15,
                color: Color(0xFFD97706),
              ),
              label: const Text('Stock Ageing'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF92400E),
                side: const BorderSide(color: Color(0xFFFDE68A)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (widget.onAdjustStock != null &&
              AuthorizationService.instance.can('inventory.adjust'))
            OutlinedButton.icon(
              onPressed: widget.onAdjustStock,
              icon: const Icon(Icons.tune_rounded, size: 15),
              label: const Text('Adjust Stock'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (AuthorizationService.instance.can('inventory.import'))
            OutlinedButton.icon(
              onPressed: widget.onImport,
              icon: const Icon(Icons.file_upload_outlined, size: 15),
              label: const Text('Import'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (AuthorizationService.instance.can('inventory.adjust'))
            OutlinedButton.icon(
              key: const ValueKey('inventory_stock_count_action_button'),
              onPressed: widget.onStockCount,
              icon: const Icon(Icons.bar_chart_rounded, size: 15),
              label: const Text('Stock Count'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (AuthorizationService.instance.can('inventory.manage'))
            ElevatedButton.icon(
              key: const ValueKey('inventory_add_product_action_button'),
              onPressed: widget.onAddProduct,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add Product'),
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
                minimumSize: const Size(0, 36),
                textStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ];

        final actionsWrap = Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: isCompact ? WrapAlignment.start : WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: actionButtons,
        );

        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 12),
              actionsWrap,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            title,
            Flexible(child: actionsWrap),
          ],
        );
      },
    );
  }

  // Filter Row
  Widget _buildFilterRow() {
    final rawLoc =
        widget.locationId ??
        CurrentBusinessService.instance.currentInventoryLocationId;
    final locationItems = <String>[
      'All Locations',
      ..._availableLocations.map((l) => l.id),
    ];
    // Resolve the currently selected inventory location value for the dropdown
    String locationDropdownValue = 'All Locations';
    if (rawLoc != 'all' && rawLoc != 'All Locations' && rawLoc != 'none') {
      if (_availableLocations.any((l) => l.id == rawLoc)) {
        locationDropdownValue = rawLoc;
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // ── Location scope selector ──────────────────────────────────────
          if (widget.locationId == null) ...[
            // only show if not externally locked
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Location',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: locationDropdownValue != 'All Locations'
                        ? const Color(0xFFFFF7ED)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: locationDropdownValue != 'All Locations'
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFFD1D5DB),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: locationDropdownValue,
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: locationDropdownValue != 'All Locations'
                            ? const Color(0xFFB45309)
                            : const Color(0xFF6B7280),
                      ),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: locationDropdownValue != 'All Locations'
                            ? const Color(0xFFB45309)
                            : const Color(0xFF1F2937),
                        fontWeight: FontWeight.w500,
                      ),
                      items: locationItems.map((id) {
                        if (id == 'All Locations') {
                          return DropdownMenuItem<String>(
                            value: 'All Locations',
                            child: Text(
                              'All Locations',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF1F2937),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          );
                        }
                        final loc = _availableLocations.firstWhere(
                          (l) => l.id == id,
                        );
                        final displayName =
                            (loc.city != null && loc.city!.trim().isNotEmpty)
                            ? '${loc.name} · ${loc.city!.trim()}'
                            : loc.name;
                        return DropdownMenuItem<String>(
                          value: id,
                          child: Text(
                            displayName,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF1F2937),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        final newLocId = val == 'All Locations' ? 'all' : val;
                        CurrentBusinessService.instance
                            .setCurrentInventoryLocationId(newLocId);
                        // _loadData() will be triggered by the listener
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
          ],
          _buildFilterDropdown(
            label: 'Category',
            value: _selectedCategory,
            items: _categories,
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _selectedCategory = val;
                _selectedCategoryId = (val != 'All Categories')
                    ? _loadedCategories
                          .firstWhere(
                            (c) => c.name == val,
                            orElse: () => ProductCategory(
                              id: 'all',
                              name: '',
                              businessId: '',
                            ),
                          )
                          .id
                    : 'all';
              });
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Season',
            value: _selectedSeason,
            items: _seasons,
            onChanged: (val) => setState(() => _selectedSeason = val!),
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Stock Status',
            value: _selectedStatus,
            items: const [
              'All Statuses',
              'In Stock',
              'Low Stock',
              'Out of Stock',
              'Draft',
              'Archived',
            ],
            onChanged: (val) => setState(() => _selectedStatus = val!),
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Supplier',
            value: _selectedSupplier,
            items: _suppliers,
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _selectedSupplier = val;
                _selectedSupplierId = (val != 'All Suppliers')
                    ? _loadedSuppliers
                          .firstWhere(
                            (s) => s.name == val,
                            orElse: () =>
                                Supplier(id: 'all', name: '', businessId: ''),
                          )
                          .id
                    : 'all';
              });
            },
          ),
          const SizedBox(width: 8),
          _buildSortDropdown(),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 32,
                child: OutlinedButton.icon(
                  onPressed: _showFiltersModal,
                  icon: Icon(
                    Icons.filter_list_rounded,
                    size: 14,
                    color: _activeFiltersCount > 0
                        ? const Color(0xFFB45309)
                        : const Color(0xFF374151),
                  ),
                  label: Text(
                    _activeFiltersCount > 0
                        ? 'Filters ($_activeFiltersCount)'
                        : 'Filters',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _activeFiltersCount > 0
                        ? const Color(0xFFB45309)
                        : const Color(0xFF374151),
                    side: BorderSide(
                      color: _activeFiltersCount > 0
                          ? const Color(0xFFD97706)
                          : const Color(0xFFD1D5DB),
                    ),
                    backgroundColor: _activeFiltersCount > 0
                        ? const Color(0xFFFFFBEB)
                        : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 32),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: _activeFiltersCount > 0
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_activeFiltersCount > 0) ...[
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 32,
                  child: TextButton.icon(
                    onPressed: _clearFilters,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Color(0xFF991B1B),
                    ),
                    label: Text(
                      'Clear Filters',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                      ),
                      backgroundColor: const Color(0xFFFEF2F2),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSortDropdown() {
    final sortOptions = [
      ('Newest Added', InventorySortColumn.dateAdded, false),
      ('Oldest Added', InventorySortColumn.dateAdded, true),
      ('Product A → Z', InventorySortColumn.product, true),
      ('Product Z → A', InventorySortColumn.product, false),
      ('Variants (Low → High)', InventorySortColumn.variants, true),
      ('Variants (High → Low)', InventorySortColumn.variants, false),
      ('Available (Low → High)', InventorySortColumn.available, true),
      ('Available (High → Low)', InventorySortColumn.available, false),
      ('Incoming (Low → High)', InventorySortColumn.incoming, true),
      ('Incoming (High → Low)', InventorySortColumn.incoming, false),
      ('Sales 30D (Low → High)', InventorySortColumn.sales30d, true),
      ('Sales 30D (High → Low)', InventorySortColumn.sales30d, false),
      ('Sell-through (Low → High)', InventorySortColumn.sellThrough, true),
      ('Sell-through (High → Low)', InventorySortColumn.sellThrough, false),
      ('Status (A → Z)', InventorySortColumn.status, true),
      ('Status (Z → A)', InventorySortColumn.status, false),
      ('Last Updated — Newest', InventorySortColumn.lastUpdated, false),
      ('Last Updated — Oldest', InventorySortColumn.lastUpdated, true),
    ];

    String currentSortLabel = sortOptions
        .firstWhere(
          (opt) => opt.$2 == _sortColumn && opt.$3 == _sortAscending,
          orElse: () => sortOptions.first,
        )
        .$1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sort',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFD1D5DB)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: currentSortLabel,
              icon: const Icon(
                Icons.swap_vert_rounded,
                size: 16,
                color: Color(0xFF6B7280),
              ),
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF1F2937),
                fontWeight: FontWeight.w500,
              ),
              items: sortOptions.map((opt) {
                return DropdownMenuItem<String>(
                  value: opt.$1,
                  child: Text(opt.$1),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                final match = sortOptions.firstWhere((opt) => opt.$1 == val);
                setState(() {
                  _sortColumn = match.$2;
                  _sortAscending = match.$3;
                });
                widget.onSortChanged?.call(_sortColumn, _sortAscending);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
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
                fontSize: 12,
                color: const Color(0xFF1F2937),
                fontWeight: FontWeight.w500,
              ),
              items: items.map((it) {
                return DropdownMenuItem<String>(value: it, child: Text(it));
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  // 4 Summary KPI Metric Cards
  Widget _buildKpiMetricsGrid() {
    final total = _products.length;
    final draftCount = _products.where((p) => p.isDraft).length;
    // Operational/published products only for stock health metrics
    final publishedProducts = _products.where((p) => !p.isDraft).toList();
    final trackedProducts = publishedProducts
        .where((p) => p.trackStockLevels)
        .toList();
    final trackedDenominator = trackedProducts.length;

    final inStockProducts = trackedProducts
        .where((p) => p.statusType == InventoryProductStatusType.healthy)
        .toList();
    final lowStockProducts = trackedProducts
        .where((p) => p.statusType == InventoryProductStatusType.lowStock)
        .toList();
    final outOfStockProducts = trackedProducts
        .where((p) => p.statusType == InventoryProductStatusType.outOfStock)
        .toList();

    final inStock = inStockProducts.length;
    final lowStock = lowStockProducts.length;
    final outOfStock = outOfStockProducts.length;

    final inStockUnits = inStockProducts.fold<int>(
      0,
      (sum, p) => sum + p.available,
    );
    final lowStockUnits = lowStockProducts.fold<int>(
      0,
      (sum, p) => sum + p.available,
    );
    final totalUnits = _products.fold<int>(0, (sum, p) => sum + p.available);

    final inStockPct = trackedDenominator == 0
        ? '0%'
        : '${((inStock / trackedDenominator) * 100).round()}%';
    final lowStockPct = trackedDenominator == 0
        ? '0%'
        : '${((lowStock / trackedDenominator) * 100).round()}%';
    final outOfStockPct = trackedDenominator == 0
        ? '0%'
        : '${((outOfStock / trackedDenominator) * 100).round()}%';

    final stylesSubtitle = draftCount > 0
        ? '$totalUnits units total • $draftCount draft'
        : '$totalUnits units total';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _buildMetricCard(
            icon: Icons.inventory_2_outlined,
            iconBg: const Color(0xFFFBF4EB),
            iconColor: const Color(0xFFB45309),
            value: '$total',
            label: 'Total Styles',
            subtitle: stylesSubtitle,
            badgeText: '100%',
            badgeBg: const Color(0xFFDCFCE7),
            badgeColor: const Color(0xFF15803D),
            tooltip: draftCount > 0
                ? 'Total Styles\nAll products and styles ($total total, $draftCount draft, ${total - draftCount} published).'
                : 'Total Styles\nAll active products and styles in the current business.',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildMetricCard(
            icon: Icons.all_inbox_rounded,
            iconBg: const Color(0xFFEFF6FF),
            iconColor: const Color(0xFF2563EB),
            value: '$inStock',
            label: 'In Stock',
            subtitle: '$inStockUnits units available',
            badgeText: inStockPct,
            badgeBg: const Color(0xFFEFF6FF),
            badgeColor: const Color(0xFF2563EB),
            tooltip:
                'In Stock\nNumber of stock-tracked styles with one or more sellable units.',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildMetricCard(
            icon: Icons.warning_amber_rounded,
            iconBg: const Color(0xFFFEF2F2),
            iconColor: const Color(0xFFEF4444),
            value: '$lowStock',
            label: 'Low Stock',
            subtitle: '$lowStockUnits units available',
            badgeText: lowStockPct,
            badgeBg: const Color(0xFFFEF3C7),
            badgeColor: const Color(0xFFD97706),
            tooltip:
                'Low Stock\nNumber of stock-tracked styles at or below their configured low-stock threshold.',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildMetricCard(
            icon: Icons.block_rounded,
            iconBg: const Color(0xFFFEF2F2),
            iconColor: const Color(0xFFEF4444),
            value: '$outOfStock',
            label: 'Out of Stock',
            subtitle: '0 units available',
            badgeText: outOfStockPct,
            badgeBg: const Color(0xFFFEE2E2),
            badgeColor: const Color(0xFFDC2626),
            tooltip:
                'Out of Stock\nNumber of stock-tracked styles with zero sellable units available.',
          ),
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String value,
    required String label,
    required String badgeText,
    required Color badgeBg,
    required Color badgeColor,
    String? subtitle,
    String? tooltip,
  }) {
    final cardContent = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    Text(
                      value,
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        badgeText,
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: badgeColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle ?? '',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF9CA3AF),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (tooltip != null && tooltip.isNotEmpty) {
      TooltipAccent accent = TooltipAccent.inventory;
      IconData tipIcon = icon;
      if (label.contains("Total Stock")) {
        accent = TooltipAccent.inventory;
        tipIcon = Icons.inventory_2_outlined;
      } else if (label.contains("In Stock")) {
        accent = TooltipAccent.healthy;
        tipIcon = Icons.check_circle_outline_rounded;
      } else if (label.contains("Low Stock")) {
        accent = TooltipAccent.warning;
        tipIcon = Icons.warning_amber_rounded;
      } else if (label.contains("Out of Stock")) {
        accent = TooltipAccent.error;
        tipIcon = Icons.block_rounded;
      }

      return ThreadStockTooltip(
        title: label,
        description: tooltip,
        icon: tipIcon,
        accent: accent,
        child: cardContent,
      );
    }
    return cardContent;
  }

  Widget _buildTableHeaderText({
    required String text,
    String? tooltip,
    bool isCenter = false,
    InventorySortColumn? sortColumn,
  }) {
    final isCurrentSort = sortColumn != null && _sortColumn == sortColumn;
    final textWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: isCenter ? Alignment.center : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: isCenter
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          Text(
            text,
            textAlign: isCenter ? TextAlign.center : TextAlign.start,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: isCurrentSort ? FontWeight.w700 : FontWeight.w600,
              color: isCurrentSort
                  ? const Color(0xFFB45309)
                  : const Color(0xFF6B7280),
            ),
          ),
          if (sortColumn != null) ...[
            const SizedBox(width: 3),
            Icon(
              isCurrentSort
                  ? (_sortAscending
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded)
                  : Icons.unfold_more_rounded,
              size: 13,
              color: isCurrentSort
                  ? const Color(0xFFB45309)
                  : const Color(0xFF9CA3AF),
            ),
          ],
        ],
      ),
    );

    Widget headerItem = textWidget;
    if (tooltip != null && tooltip.isNotEmpty) {
      TooltipAccent accent = TooltipAccent.neutral;
      IconData tipIcon = Icons.info_outline_rounded;
      if (text.contains('Available')) {
        accent = TooltipAccent.healthy;
        tipIcon = Icons.inventory_2_outlined;
      } else if (text.contains('Committed')) {
        accent = TooltipAccent.warning;
        tipIcon = Icons.lock_outline_rounded;
      } else if (text.contains('Incoming')) {
        accent = TooltipAccent.purchasing;
        tipIcon = Icons.move_to_inbox_rounded;
      } else if (text.contains('Sales 30D')) {
        accent = TooltipAccent.sales;
        tipIcon = Icons.analytics_outlined;
      } else if (text.contains('Sell-through')) {
        accent = TooltipAccent.sales;
        tipIcon = Icons.percent_rounded;
      } else if (text.contains('Variants')) {
        accent = TooltipAccent.inventory;
        tipIcon = Icons.style_outlined;
      } else if (text.contains('Status')) {
        accent = TooltipAccent.neutral;
        tipIcon = Icons.info_outline_rounded;
      }

      headerItem = ThreadStockTooltip(
        title: text,
        description: tooltip,
        icon: tipIcon,
        accent: accent,
        child: textWidget,
      );
    }

    if (sortColumn != null) {
      return InkWell(
        onTap: () => _toggleSort(sortColumn),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: headerItem,
        ),
      );
    }

    return headerItem;
  }

  Future<void> _loadFocusedProductGallery(String productId) async {
    final loadToken = ++_galleryLoadToken;
    final businessId =
      widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;
    final locationGeneration =
      CurrentBusinessService.instance.locationGeneration;
    bool isCurrentRequest() =>
      mounted &&
      loadToken == _galleryLoadToken &&
      _focusedProductId == productId &&
      businessId ==
        (widget.businessId ??
          CurrentBusinessService.instance.currentBusinessId) &&
      locationGeneration ==
        CurrentBusinessService.instance.locationGeneration;

    try {
      final media = await ProductMediaResolver.loadProductGallery(
      productId,
      businessId: businessId,
      );
      if (!isCurrentRequest()) return;
      setState(() {
        _focusedProductMedia = media;
        final defaultItem =
            ProductMediaResolver.resolveProductPrimaryFromImages(media);
        if (defaultItem != null) {
          final idx = media.indexOf(defaultItem);
          _selectedGalleryImageIndex = idx >= 0 ? idx : 0;
        } else {
          _selectedGalleryImageIndex = 0;
        }
      });
    } catch (_) {
      if (isCurrentRequest()) {
        setState(() {
          _focusedProductMedia = ProductMediaRepository.instance
              .getMediaForProduct(productId, businessId: businessId);
        });
      }
    }
  }

  void _selectProductForViewing(String productId) {
    setState(() {
      _focusedProductId = productId;
      _selectedGalleryImageIndex = 0;
    });
    _loadFocusedProductGallery(productId);
  }

  void _toggleProductCheckbox(String productId) {
    setState(() {
      if (_selectedProductIds.contains(productId)) {
        _selectedProductIds.remove(productId);
      } else {
        _selectedProductIds.add(productId);
      }

      for (final p in _products) {
        p.isSelected = _selectedProductIds.contains(p.id);
      }
    });
  }

  void _toggleProductSelection(String productId, {bool isRowTap = false}) {
    if (isRowTap) {
      _selectProductForViewing(productId);
    } else {
      _toggleProductCheckbox(productId);
    }
  }

  void _toggleSelectAll() {
    setState(() {
      if (_allVisibleSelected) {
        for (final p in _sortedProducts) {
          _selectedProductIds.remove(p.id);
        }
      } else {
        for (final p in _sortedProducts) {
          _selectedProductIds.add(p.id);
        }
      }

      for (final p in _products) {
        p.isSelected = _selectedProductIds.contains(p.id);
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedProductIds.clear();
      for (final p in _products) {
        p.isSelected = false;
      }
    });
  }

  void _switchGalleryToVariant(
    InventoryProductRow product,
    ProductVariant variant,
  ) {
    final items = _focusedProductMedia.isNotEmpty
        ? _focusedProductMedia
        : (product.imagePath.isNotEmpty
              ? [
                  ProductImageItem(
                    id: 'fallback_${product.id}',
                    name: 'Product Image',
                    size: 0,
                    createdAt: DateTime.now(),
                    remoteUrl: product.imagePath,
                    isPrimary: true,
                  ),
                ]
              : <ProductImageItem>[]);

    if (items.isEmpty) return;

    final resolved = ProductMediaResolver.resolveVariantImageFromImages(
      items,
      variant,
    );
    if (resolved != null) {
      final idx = items.indexWhere((it) => it.id == resolved.id);
      if (idx != -1) {
        setState(() {
          _selectedGalleryImageIndex = idx;
        });
      }
    }
  }

  void _handleBulkRestock() {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    if (selected.length == 1) {
      _handleReplenish(selected.first);
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.add_shopping_cart_rounded,
              color: Color(0xFFD97706),
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Restock ${selected.length} Products',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16,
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
              Text(
                'A purchase order draft will be created with prefilled details for the selected products:',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF4B5563),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: selected.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 10),
                  itemBuilder: (context, index) {
                    final p = selected[index];
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${p.sku} • ${p.available} units available',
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
                  },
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
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _handleReplenish(selected.first);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Purchase order prefilled with ${selected.first.name} (${selected.length} items queued for restock).',
                  ),
                  backgroundColor: const Color(0xFFD97706),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Proceed to Restock',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _handleBulkAdjustStock() {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    if (widget.onAdjustStock != null) {
      widget.onAdjustStock!();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stock adjustment opened for ${selected.length} selected products.',
          ),
          backgroundColor: const Color(0xFF181513),
        ),
      );
    } else if (widget.onAdjustProductStock != null) {
      widget.onAdjustProductStock!(selected.first.id);
    }
  }

  Future<void> _handleBulkChangeStatus() async {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    String newStatus = 'active';

    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Change Status (${selected.length} Products)',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Select the inventory status to apply to all ${selected.length} selected products:',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF4B5563),
                  ),
                ),
                const SizedBox(height: 14),
                ...[
                  (
                    'active',
                    'Active',
                    'Visible and available for orders & sales',
                  ),
                  (
                    'draft',
                    'Draft',
                    'Hidden from active catalog channels while editing',
                  ),
                  (
                    'archived',
                    'Archived',
                    'Deactivated and removed from active operations',
                  ),
                ].map((opt) {
                  final isChecked = newStatus == opt.$1;
                  return InkWell(
                    onTap: () => setDialogState(() => newStatus = opt.$1),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isChecked
                            ? const Color(0xFFFAF7F0)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isChecked
                              ? const Color(0xFFB48228)
                              : const Color(0xFFE5E7EB),
                          width: isChecked ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isChecked
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: isChecked
                                ? const Color(0xFFB48228)
                                : const Color(0xFF9CA3AF),
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.$2,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                                Text(
                                  opt.$3,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(newStatus),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                'Apply Status Change',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed != null && mounted) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        for (final p in selected) {
          await repo.updateProductStatus(
            p.id,
            confirmed,
            businessId: widget.businessId,
          );
        }
        _clearSelection();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Successfully updated ${selected.length} products to "$confirmed".',
              ),
              backgroundColor: const Color(0xFF15803D),
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to update product statuses: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  Future<void> _handleBulkDelete() async {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;

    final totalVariants = selected.fold<int>(
      0,
      (sum, p) => sum + p.variantsCount,
    );
    final totalStock = selected.fold<int>(0, (sum, p) => sum + p.available);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFDC2626),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Delete ${selected.length} selected ${selected.length == 1 ? "product" : "products"}?',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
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
              Text(
                'You are about to permanently delete ${selected.length} ${selected.length == 1 ? "product" : "products"} from your catalog.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Impact Summary',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF991B1B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '• $totalVariants total variants affected\n'
                            '• $totalStock total units of stock in inventory\n'
                            '• Linked stock history & draft records will be permanently removed.',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFFB91C1C),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
              backgroundColor: const Color(0xFFFEF2F2),
              side: const BorderSide(color: Color(0xFFFECACA)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Delete Products',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        for (final p in selected) {
          await repo.deleteProduct(p.id, businessId: widget.businessId);
        }
        _clearSelection();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Successfully deleted ${selected.length} products.',
              ),
              backgroundColor: const Color(0xFF181513),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to delete products: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  Widget _buildBulkActionBar() {
    return Container(
      key: const ValueKey('bulk_product_action_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5D8BE), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF181513).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 680;
          final isMedium = constraints.maxWidth < 860;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3EAD7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Color(0xFFB48228),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$_selectedCount ${_selectedCount == 1 ? 'product' : 'products'} selected',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 3,
                        height: 3,
                        decoration: const BoxDecoration(
                          color: Color(0xFF94A3B8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('clear_selection_btn'),
                        onTap: _clearSelection,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            'Clear selection',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF92400E),
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Primary operational: Restock
                      _buildCompactActionButton(
                        key: const ValueKey('bulk_action_restock'),
                        icon: Icons.inventory_2_outlined,
                        label: 'Restock',
                        isOperational: true,
                        onTap: _handleBulkRestock,
                      ),
                      const SizedBox(width: 6),

                      // Primary operational: Adjust Stock
                      _buildCompactActionButton(
                        key: const ValueKey('bulk_action_adjust'),
                        icon: Icons.tune_rounded,
                        label: 'Adjust Stock',
                        isOperational: true,
                        onTap: _handleBulkAdjustStock,
                      ),
                      const SizedBox(width: 6),

                      if (!isNarrow && !isMedium) ...[
                        _buildCompactActionButton(
                          key: const ValueKey('bulk_action_export'),
                          icon: Icons.download_rounded,
                          label: 'Export',
                          onTap: _generateInventoryReport,
                        ),
                        const SizedBox(width: 6),
                      ],

                      PopupMenuButton<String>(
                        tooltip: 'More actions',
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        onSelected: (val) {
                          switch (val) {
                            case 'status':
                              _handleBulkChangeStatus();
                              break;
                            case 'export':
                              _generateInventoryReport();
                              break;
                            case 'delete':
                              _handleBulkDelete();
                              break;
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'status',
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 16,
                                  color: Color(0xFF4B5563),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Change Status',
                                  style: GoogleFonts.inter(fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          if (isNarrow || isMedium)
                            PopupMenuItem(
                              value: 'export',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.download_rounded,
                                    size: 16,
                                    color: Color(0xFF4B5563),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Export',
                                    style: GoogleFonts.inter(fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                          if (isNarrow)
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: Color(0xFFDC2626),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Delete',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFD6CEBA)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'More',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF374151),
                                ),
                              ),
                              const Icon(
                                Icons.arrow_drop_down,
                                size: 16,
                                color: Color(0xFF374151),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (!isNarrow) ...[
                        const SizedBox(width: 6),
                        _buildCompactActionButton(
                          key: const ValueKey('bulk_action_delete'),
                          icon: Icons.delete_outline_rounded,
                          label: 'Delete',
                          isDestructive: true,
                          onTap: _handleBulkDelete,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCompactActionButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isOperational = false,
    bool isDestructive = false,
  }) {
    Color borderColor;
    Color bgColor;
    Color fgColor;

    if (isDestructive) {
      borderColor = const Color(0xFFFECACA);
      bgColor = const Color(0xFFFEF2F2);
      fgColor = const Color(0xFFDC2626);
    } else if (isOperational) {
      borderColor = const Color(0xFFFDE68A);
      bgColor = const Color(0xFFFFFBEB);
      fgColor = const Color(0xFF92400E);
    } else {
      borderColor = const Color(0xFFD6CEBA);
      bgColor = Colors.white;
      fgColor = const Color(0xFF1E293B);
    }

    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fgColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Product Table Card
  Widget _buildProductsTableCard() {
    final sorted = _sortedProducts;
    final totalPages = sorted.isEmpty
        ? 1
        : ((sorted.length + _pageSize - 1) ~/ _pageSize);
    final safePage = _currentPage.clamp(0, totalPages - 1);
    final startIdx = sorted.isEmpty ? 0 : safePage * _pageSize;
    final endIdx = sorted.isEmpty
        ? 0
        : (startIdx + _pageSize).clamp(0, sorted.length);
    final pageItems = sorted.isEmpty
        ? const <InventoryProductRow>[]
        : sorted.sublist(startIdx, endIdx);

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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _toggleSelectAll,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 20,
                    child: Icon(
                      _allVisibleSelected
                          ? Icons.check_box_rounded
                          : (_anyVisibleSelected
                                ? Icons.indeterminate_check_box_rounded
                                : Icons.check_box_outline_blank),
                      size: 18,
                      color: _anyVisibleSelected
                          ? const Color(0xFF181513)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 32,
                  child: _buildTableHeaderText(
                    text: 'Product',
                    sortColumn: InventorySortColumn.product,
                  ),
                ),
                Expanded(
                  flex: 14,
                  child: _buildTableHeaderText(
                    text: 'Variants',
                    sortColumn: InventorySortColumn.variants,
                    tooltip:
                        'Number of product variants such as size, color, or material.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Available',
                    sortColumn: InventorySortColumn.available,
                    tooltip:
                        'Sellable units currently available at the selected location(s).',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Incoming',
                    sortColumn: InventorySortColumn.incoming,
                    tooltip:
                        'Units expected from open purchase orders or inbound transfers.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Sales 30D',
                    sortColumn: InventorySortColumn.sales30d,
                    tooltip: 'Units sold during the last 30 days.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Sell-through %',
                    sortColumn: InventorySortColumn.sellThrough,
                    tooltip:
                        'Percentage of available inventory sold during the measured period.',
                  ),
                ),
                Expanded(
                  flex: 16,
                  child: Center(
                    child: _buildTableHeaderText(
                      text: 'Status',
                      isCenter: true,
                      sortColumn: InventorySortColumn.status,
                      tooltip:
                          'Inventory status based on stock tracking, available quantity, and low-stock threshold.',
                    ),
                  ),
                ),
                const SizedBox(width: 24),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Rows
          if (sorted.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 36,
                      color: Color(0xFF94A3B8),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _products.isEmpty
                          ? 'No products found'
                          : 'No matching products',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _products.isEmpty
                          ? 'Products added to your catalog will appear here.'
                          : 'Try adjusting your filters to find what you are looking for.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    if (_products.isEmpty &&
                        widget.onAddProduct != null &&
                        AuthorizationService.instance.can('inventory.manage')) ...[
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        key: const ValueKey('empty_catalog_add_product_btn'),
                        onPressed: widget.onAddProduct,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Add Product'),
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
                      ),
                    ],
                    if (_products.isNotEmpty && _activeFiltersCount > 0) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const ValueKey('empty_search_clear_filters_btn'),
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.close_rounded, size: 14),
                        label: const Text('Clear Filters'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF991B1B),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                          backgroundColor: const Color(0xFFFEF2F2),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else ...[
            for (int i = 0; i < pageItems.length; i++) ...[
              _buildTableRow(startIdx + i, pageItems[i]),
              const Divider(height: 1, color: Color(0xFFF7F5F0)),
            ],
          ],

          // Table Pagination Footer
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  sorted.isEmpty
                      ? 'Showing 0 of 0 products'
                      : 'Showing ${startIdx + 1}–$endIdx of ${sorted.length} products',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                Row(
                  children: [
                    InkWell(
                      onTap: safePage > 0
                          ? () => setState(() => _currentPage = safePage - 1)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 15,
                          color: safePage > 0
                              ? const Color(0xFF1E293B)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      constraints: const BoxConstraints(minWidth: 24),
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFD97706)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${safePage + 1} / $totalPages',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: safePage + 1 < totalPages
                          ? () => setState(() => _currentPage = safePage + 1)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: safePage + 1 < totalPages
                              ? const Color(0xFF1E293B)
                              : const Color(0xFF94A3B8),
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
    );
  }

  Widget _buildTableRow(int index, InventoryProductRow item) {
    final isBulkSelected = _selectedProductIds.contains(item.id);
    final isCheckboxSelected = isBulkSelected;
    final isFocused = item.id == _focusedProductId;

    Color rowBackground;
    Border rowBorder;

    if (isBulkSelected && isFocused) {
      // Focused + bulk selected: same selected tint + stronger left accent
      rowBackground = const Color(0xFFF6F0E6);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        bottom: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        left: BorderSide(color: Color(0xFFB48228), width: 3.5),
        right: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
      );
    } else if (isBulkSelected) {
      // Bulk selected: 8–10% warm tint + checked checkbox
      rowBackground = const Color(0xFFF6F0E6);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        bottom: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        left: BorderSide(color: Color(0xFFB48228), width: 2.0),
        right: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
      );
    } else if (isFocused) {
      // Focused: 3–5% warm tint + small left accent (weaker than checkbox selection)
      // very light warm ivory background, 2px warm/gold left accent, thin warm border
      rowBackground = const Color(0xFFFAF7F2);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
        bottom: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
        left: BorderSide(color: Color(0xFFD4A359), width: 2.0),
        right: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
      );
    } else {
      // Normal: white/ivory, no hover tint
      rowBackground = Colors.white;
      rowBorder = const Border(
        bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1.0),
        left: BorderSide(color: Colors.transparent, width: 2.0),
      );
    }

    return Semantics(
      selected: isBulkSelected,
      label:
          '${item.name}, ${isBulkSelected ? "selected" : (isFocused ? "focused" : "not selected")}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _selectProductForViewing(item.id);
        },
        child: Container(
          decoration: BoxDecoration(color: rowBackground, border: rowBorder),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              FocusableActionDetector(
                shortcuts: {
                  SingleActivator(LogicalKeyboardKey.space):
                      const ActivateIntent(),
                },
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) => _toggleProductCheckbox(item.id),
                  ),
                },
                child: Semantics(
                  checked: isCheckboxSelected,
                  label: 'Select ${item.name}',
                  child: Tooltip(
                    message: isCheckboxSelected
                        ? 'Unselect product'
                        : 'Select product',
                    child: InkWell(
                      onTap: () {
                        _toggleProductCheckbox(item.id);
                      },
                      borderRadius: BorderRadius.circular(4),
                      focusColor: const Color(
                        0xFFE5D8BE,
                      ).withValues(alpha: 0.5),
                      child: Padding(
                        padding: const EdgeInsets.all(2.0),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: Icon(
                            isCheckboxSelected
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank,
                            size: 18,
                            color: isCheckboxSelected
                                ? const Color(0xFF181513)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Product image + name + sku
              Expanded(
                flex: 32,
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SafeImage(
                        source: item.imagePath,
                        width: 34,
                        height: 34,
                        fit: BoxFit.cover,
                        borderRadius: BorderRadius.circular(6),
                        fallback: Container(
                          width: 34,
                          height: 34,
                          color: const Color(0xFFF1F5F9),
                          child: const Icon(
                            Icons.checkroom_rounded,
                            size: 16,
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
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            item.sku,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Variants
              Expanded(
                flex: 14,
                child: Text(
                  '${item.variantsCount} variant${item.variantsCount == 1 ? '' : 's'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),

              // Available
              Expanded(
                flex: 13,
                child: Text(
                  '${item.available}',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
              ),

              // Incoming
              Expanded(
                flex: 13,
                child: Text(
                  '${item.incoming}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Sales 30D
              Expanded(
                flex: 13,
                child: Text(
                  '${item.sales30d}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Sell-through %
              Expanded(
                flex: 13,
                child: Text(
                  '${item.sellThroughPct}%',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Status Badge
              Expanded(
                flex: 16,
                child: Center(
                  child: item.isDraft
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStatusBadge(item.status, item.statusType),
                              const SizedBox(width: 4),
                              MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: () {
                                    if (widget.onEditProduct != null) {
                                      widget.onEditProduct!(item.id);
                                    } else {
                                      widget.onViewProductDetails?.call(
                                        item.id,
                                      );
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFD6CEBA),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.edit_outlined,
                                          size: 11,
                                          color: Color(0xFF574E45),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Edit',
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF574E45),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _buildStatusBadge(item.status, item.statusType),
                ),
              ),

              // Actions Three-Dot Menu
              PopupMenuButton<String>(
                tooltip: 'Product actions',
                splashRadius: 16,
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onSelected: (value) async {
                  switch (value) {
                    case 'view_details':
                      widget.onViewProductDetails?.call(item.id);
                      break;
                    case 'edit_product':
                      if (widget.onEditProduct != null) {
                        widget.onEditProduct!(item.id);
                      } else {
                        widget.onViewProductDetails?.call(item.id);
                      }
                      break;
                    case 'publish_product':
                      await _handlePublishDraft(item);
                      break;
                    case 'delete_draft':
                      await _confirmDeleteDraft(item);
                      break;
                    case 'add_variant':
                      await _openAddVariantDialog(item);
                      break;
                    case 'adjust_stock':
                      if (widget.onAdjustProductStock != null) {
                        widget.onAdjustProductStock!(item.id);
                      } else if (widget.onAdjustStock != null) {
                        widget.onAdjustStock!();
                      }
                      break;
                    case 'toggle_tracking':
                      await _toggleProductTracking(item);
                      break;
                    case 'stock_history':
                      if (widget.onProductStockHistory != null) {
                        widget.onProductStockHistory!(item.id);
                      } else if (widget.onStockHistory != null) {
                        widget.onStockHistory!();
                      }
                      break;
                    case 'archive_product':
                      await _confirmArchiveProduct(item);
                      break;
                  }
                },
                itemBuilder: (context) {
                  // If authorization is currently loading, show a loading item rather than a disabled menu
                  if (AuthorizationService.instance.isLoading) {
                    return <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        enabled: false,
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFB45309),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Checking permissions...',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ];
                  }

                  final canView = AuthorizationService.instance.can(
                    'inventory.view',
                  );
                  final canManage = AuthorizationService.instance.can(
                    'inventory.manage',
                  );
                  final canAdjust = AuthorizationService.instance.can(
                    'inventory.adjust',
                  );
                  final isTrackingDisabled =
                      item.statusType ==
                      InventoryProductStatusType.trackingDisabled;

                  if (item.isDraft) {
                    return <PopupMenuEntry<String>>[
                      if (canManage)
                        PopupMenuItem(
                          value: 'edit_product',
                          child: _buildMenuItem(
                            Icons.edit_outlined,
                            'Edit Product',
                            true,
                          ),
                        ),
                      if (canManage)
                        PopupMenuItem(
                          value: 'publish_product',
                          child: _buildMenuItem(
                            Icons.cloud_upload_outlined,
                            'Publish Product',
                            true,
                          ),
                        ),
                      if (canManage) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete_draft',
                          child: _buildMenuItem(
                            Icons.delete_outline_rounded,
                            'Delete Draft',
                            true,
                            isDestructive: true,
                          ),
                        ),
                      ],
                    ];
                  }

                  return <PopupMenuEntry<String>>[
                    PopupMenuItem(
                      value: 'view_details',
                      enabled: canView,
                      child: _buildMenuItem(
                        Icons.visibility_outlined,
                        'View Details',
                        canView,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'edit_product',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.edit_outlined,
                        'Edit Product',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'add_variant',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.add_circle_outline_rounded,
                        'Add Variant',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'adjust_stock',
                      enabled: canAdjust,
                      child: _buildMenuItem(
                        Icons.tune_rounded,
                        'Adjust Stock',
                        canAdjust,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle_tracking',
                      enabled: canManage,
                      child: _buildMenuItem(
                        isTrackingDisabled
                            ? Icons.sensors_outlined
                            : Icons.sensors_off_outlined,
                        isTrackingDisabled
                            ? 'Enable Tracking'
                            : 'Disable Tracking',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'stock_history',
                      enabled: canView,
                      child: _buildMenuItem(
                        Icons.history_rounded,
                        'Stock History',
                        canView,
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'archive_product',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.archive_outlined,
                        'Archive Product',
                        canManage,
                        isDestructive: true,
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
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

  Future<void> _openAddVariantDialog(InventoryProductRow product) async {
    final created = await showDialog<ProductVariant>(
      context: context,
      builder: (ctx) => AddProductVariantDialog(
        productId: product.id,
        productName: product.name,
        businessId: widget.businessId,
        productRepository: widget.productRepository,
        locationRepository: widget.locationRepository,
      ),
    );
    if (created != null) {
      await _loadData();
      if (mounted) {
        setState(() {
          _focusedProductId = product.id;
        });
      }
    }
  }

  Future<void> _toggleProductTracking(InventoryProductRow product) async {
    final isCurrentlyDisabled =
        product.statusType == InventoryProductStatusType.trackingDisabled;
    final enable = isCurrentlyDisabled;
    try {
      final repo = widget.productRepository ?? ProductRepository();
      await repo.toggleTracking(
        product.id,
        trackStockLevels: enable,
        businessId: widget.businessId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              enable
                  ? 'Stock tracking enabled for ${product.name}'
                  : 'Stock tracking disabled for ${product.name}',
            ),
            backgroundColor: const Color(0xFF181513),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update tracking: $e'),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _confirmArchiveProduct(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Archive Product',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to archive "${product.name}"? It will be hidden from the active catalog. Existing stock and order history will be preserved.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Archive',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        await repo.archiveProduct(product.id, businessId: widget.businessId);
        if (_focusedProductId == product.id) {
          _focusedProductId = null;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Product "${product.name}" archived.'),
              backgroundColor: const Color(0xFF181513),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to archive product: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _handlePublishDraft(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Publish Product',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Publish "${product.name}" to make it active in your catalog and inventory?',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Publish',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        final fullProd = await repo.getProduct(product.id);
        if (fullProd != null) {
          await repo.updateProduct(fullProd.copyWith(status: 'active'));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Product "${product.name}" published.'),
                backgroundColor: const Color(0xFF181513),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          await _loadData();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to publish product: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmDeleteDraft(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Delete Draft',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to delete draft "${product.name}"? This action cannot be undone.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        await repo.deleteProduct(product.id, businessId: widget.businessId);
        if (_focusedProductId == product.id) {
          _focusedProductId = null;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Draft "${product.name}" deleted.'),
              backgroundColor: const Color(0xFF181513),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to delete draft: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Widget _buildStatusBadge(String text, InventoryProductStatusType type) {
    if (type == InventoryProductStatusType.draft) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFFF3EFEA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2DDD5)),
        ),
        child: Text(
          'Draft',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF574E45),
          ),
        ),
      );
    }
    Color bg;
    Color fg;
    String label = text;
    if (type == InventoryProductStatusType.trackingDisabled) {
      label = 'Tracking Disabled';
      bg = const Color(0xFFF1F5F9);
      fg = const Color(0xFF64748B);
    } else if (type == InventoryProductStatusType.healthy) {
      label = text == 'Draft' ? 'Draft' : 'In Stock';
      bg = const Color(0xFFDCFCE7);
      fg = const Color(0xFF15803D);
    } else if (type == InventoryProductStatusType.lowStock) {
      label = 'Low Stock';
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFD97706);
    } else if (type == InventoryProductStatusType.outOfStock) {
      label = 'Out of Stock';
      bg = const Color(0xFFFEE2E2);
      fg = const Color(0xFFDC2626);
    } else {
      bg = const Color(0xFFF1F5F9);
      fg = const Color(0xFF64748B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  // Multi-Select Summary Drawer (Right Card when multiple items selected)
  Widget _buildMultiSelectSummaryDrawer() {
    final selected = _selectedProducts;
    final totalUnits = selected.fold<int>(0, (sum, p) => sum + p.available);
    final totalVariants = selected.fold<int>(
      0,
      (sum, p) => sum + p.variantsCount,
    );
    final lowStockCount = selected
        .where((p) => p.statusType == InventoryProductStatusType.lowStock)
        .length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF181513).withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: Count + Clear
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF7F0),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE5D8BE)),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.checklist_rounded,
                      size: 16,
                      color: Color(0xFFB48228),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${selected.length} Products Selected',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: _clearSelection,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    'Clear',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Aggregate Metrics Summary Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF8F5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFEFE9DE)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total Stock',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$totalUnits units',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                      Text(
                        'available in inventory',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 38, color: const Color(0xFFE5D8BE)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Variants',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$totalVariants variants',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                      Text(
                        'across catalog SKUs',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (lowStockCount > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$lowStockCount low stock products',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Action Buttons: [Restock] & [Adjust Stock]
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _handleBulkRestock,
                  icon: const Icon(Icons.inventory_2_outlined, size: 15),
                  label: Text(
                    'Restock',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _handleBulkAdjustStock,
                  icon: const Icon(Icons.tune_rounded, size: 15),
                  label: Text(
                    'Adjust Stock',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1E293B),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 12),

          // Selected Items Mini List
          Text(
            'Selected Items',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF64748B),
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: selected.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final p = selected[index];
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFBFBFB),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SafeImage(
                          source: p.imagePath,
                          width: 28,
                          height: 28,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E293B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${p.sku} • ${p.available} units',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Unselect',
                        icon: const Icon(Icons.close_rounded, size: 14),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 20,
                          minHeight: 20,
                        ),
                        color: const Color(0xFF94A3B8),
                        onPressed: () => _toggleProductSelection(p.id),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Selected Product Drawer (Right Card)
  Widget _buildSelectedProductDrawer() {
    if (_focusedProductId == null && _selectedCount > 1) {
      return _buildMultiSelectSummaryDrawer();
    }

    final product = _currentSelectedProduct;

    if (product == null) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drawer Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Product',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: Color(0xFF6B7280),
                ),
                tooltip: 'Close details',
                splashRadius: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () {
                  setState(() {
                    _focusedProductId = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Product Media Gallery (Hero + Compact Thumbnails)
          _buildProductMediaGallery(product),
          const SizedBox(height: 14),

          // Product Name and SKU Details
          InkWell(
            onTap: () => widget.onViewProductDetails?.call(product.id),
            child: Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            product.supplierName != null && product.supplierName!.isNotEmpty
                ? 'SKU: ${product.sku}  •  ${product.categoryName ?? 'General'}  •  ${product.supplierName}'
                : 'SKU: ${product.sku}  •  ${product.categoryName ?? 'General'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: const Color(0xFF6B7280),
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 14),

          // Navigation Tabs: Overview, Variants, Activity
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildDrawerTab('Overview', 0),
                const SizedBox(width: 16),
                _buildDrawerTab('Variants (${product.variantsCount})', 1),
                const SizedBox(width: 16),
                _buildDrawerTab('Activity', 2),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 14),

          // Drawer Tab Content
          if (_selectedTabIndex == 1)
            _buildDrawerVariantsList(product)
          else if (_selectedTabIndex == 2)
            _buildDrawerActivity(product)
          else
            _buildDrawerOverview(product),
        ],
      ),
    );
  }

  Widget _buildProductMediaGallery(InventoryProductRow product) {
    // 1. Build color mapping from product variants: colorOptionValueId -> color name
    final colorMap = <String, String>{};
    for (final v in product.variants) {
      if (v.colorOptionValueId != null &&
          v.color != null &&
          v.color!.isNotEmpty) {
        colorMap[v.colorOptionValueId!] = v.color!;
      }
    }

    // 2. Resolve gallery items from real product media
    final List<ProductImageItem> items;
    if (_focusedProductMedia.isNotEmpty) {
      items = _focusedProductMedia;
    } else if (product.imagePath.isNotEmpty) {
      items = [
        ProductImageItem(
          id: 'fallback_${product.id}',
          name: 'Product Image',
          size: 0,
          createdAt: DateTime.now(),
          remoteUrl: product.imagePath,
          isPrimary: true,
        ),
      ];
    } else {
      items = const [];
    }

    if (items.isEmpty) {
      return InkWell(
        onTap: () => widget.onViewProductDetails?.call(product.id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: double.infinity,
          height: 210,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Icon(
              Icons.checkroom_rounded,
              size: 48,
              color: Color(0xFF94A3B8),
            ),
          ),
        ),
      );
    }

    int activeIndex = _selectedGalleryImageIndex;
    if (activeIndex < 0 || activeIndex >= items.length) {
      activeIndex = 0;
    }
    final activeItem = items[activeIndex];

    // Determine label for active image
    String? activeColorLabel;
    if (activeItem.colorOptionValueId != null &&
        activeItem.colorOptionValueId!.isNotEmpty) {
      activeColorLabel = colorMap[activeItem.colorOptionValueId] ?? 'Color';
    } else if (activeItem.isPrimary) {
      activeColorLabel = 'Primary';
    } else {
      activeColorLabel = 'General';
    }

    final activeImageSource =
        activeItem.remoteUrl ??
        activeItem.path ??
        activeItem.storagePath ??
        product.imagePath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Main Hero Image
        InkWell(
          onTap: () => widget.onViewProductDetails?.call(product.id),
          borderRadius: BorderRadius.circular(8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                SafeImage(
                  source: activeImageSource,
                  width: double.infinity,
                  height: 210,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(8),
                  fallback: Container(
                    width: double.infinity,
                    height: 210,
                    color: const Color(0xFFF1F5F9),
                    child: const Icon(
                      Icons.checkroom_rounded,
                      size: 48,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
                // Small unobtrusive color / general badge (Requirement 11)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B).withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      activeColorLabel,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
                // Counter badge if multiple images
                if (items.length > 1)
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${activeIndex + 1} / ${items.length}',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Compact thumbnail strip directly underneath (Requirement 8 & 10)
        if (items.length > 1) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 72,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final it = items[idx];
                final isSelected = idx == activeIndex;
                final thumbColorLabel =
                    it.colorOptionValueId != null &&
                        it.colorOptionValueId!.isNotEmpty
                    ? (colorMap[it.colorOptionValueId] ?? 'Color')
                    : (it.isPrimary ? 'Primary' : 'General');
                final thumbSource =
                    it.remoteUrl ?? it.path ?? it.storagePath ?? '';

                return Semantics(
                  label: 'View $thumbColorLabel image',
                  button: true,
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedGalleryImageIndex = idx;
                      });
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 56,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFFFFBEB)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFFB45309)
                              : const Color(0xFFE2E8F0),
                          width: isSelected ? 2.0 : 1.0,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: SafeImage(
                              source: thumbSource,
                              width: 50,
                              height: 44,
                              fit: BoxFit.cover,
                              fallback: Container(
                                width: 50,
                                height: 44,
                                color: const Color(0xFFF1F5F9),
                                child: const Icon(
                                  Icons.image_outlined,
                                  size: 18,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            thumbColorLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? const Color(0xFFB45309)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleEnableTracking(InventoryProductRow product) async {
    try {
      final repo = widget.productRepository ?? ProductRepository();
      final fullProd = await repo.getProduct(product.id);
      if (fullProd != null) {
        await repo.updateProduct(fullProd.copyWith(trackStockLevels: true));
        _loadData();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to enable stock tracking: $e'),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _buildDrawerOverview(InventoryProductRow product) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (product.isDraft) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9F7F5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2DDD5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.edit_note_rounded,
                      size: 18,
                      color: Color(0xFF574E45),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Draft Product',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF2C241E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'This product is saved as a draft and is not published or operational yet.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () {
                    if (widget.onEditProduct != null) {
                      widget.onEditProduct!(product.id);
                    } else {
                      widget.onViewProductDetails?.call(product.id);
                    }
                  },
                  icon: const Icon(Icons.edit_outlined, size: 14),
                  label: const Text('Edit Draft & Publish'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ] else if (product.statusType ==
            InventoryProductStatusType.trackingDisabled) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.sensors_off_outlined,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Tracking Disabled',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Stock tracking is disabled for this product.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () => _handleEnableTracking(product),
                  icon: const Icon(Icons.tune, size: 14),
                  label: const Text('Enable Tracking'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ] else if (product.available == 0) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 16,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _isLocationScoped
                            ? 'No stock at $_currentLocationName'
                            : 'No stock recorded',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _isLocationScoped
                      ? 'Stock tracking is active, but this product has no inventory balance at the selected location.'
                      : (_getOtherLocationsStock(product.id).isNotEmpty
                            ? 'Stock tracking is active, but no inventory balance exists at the selected filter.'
                            : 'Stock tracking is active, but no balance exists across locations.'),
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF78350F),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      key: const ValueKey('add_stock_btn'),
                      onPressed: () {
                        if (widget.onAdjustStock != null) {
                          widget.onAdjustStock!();
                        }
                      },
                      icon: const Icon(Icons.add, size: 14),
                      label: const Text('Add Stock'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('replenish_stock_btn_empty'),
                      onPressed: () => _handleReplenish(product),
                      icon: const Icon(Icons.sync_alt_rounded, size: 14),
                      label: const Text('Replenish'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF92400E),
                        side: const BorderSide(color: Color(0xFFFDE68A)),
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_isLocationScoped &&
              _getOtherLocationsStock(product.id).isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('cross_location_stock_hint'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.store_mall_directory_outlined,
                        size: 15,
                        color: Color(0xFF166534),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Stock available at other locations',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF166534),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ..._getOtherLocationsStock(product.id).map(
                    (other) => Padding(
                      padding: const EdgeInsets.only(
                        left: 21,
                        top: 2,
                        bottom: 2,
                      ),
                      child: Text(
                        '${other.name} — ${other.available} units',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
        ],

        // Stock Stats List
        _buildStatRow(
          icon: Icons.inventory_2_outlined,
          label: 'Available Stock',
          value: '${product.available} units',
          valueColor: product.available > 0
              ? const Color(0xFF15803D)
              : const Color(0xFFDC2626),
        ),
        const SizedBox(height: 12),
        _buildStatRow(
          icon: Icons.access_time_rounded,
          label: 'Committed',
          value: '${product.committed} units',
          valueColor: const Color(0xFF111827),
        ),
        const SizedBox(height: 12),
        _buildStatRow(
          icon: Icons.file_upload_outlined,
          label: 'Incoming',
          value: '${product.incoming} units',
          valueColor: const Color(0xFF111827),
        ),
        const SizedBox(height: 12),
        _buildLowStockThresholdSection(product),
        const SizedBox(height: 12),
        _buildStatRow(
          icon: Icons.calendar_today_outlined,
          label: 'Expected Lead Time',
          value: 'N/A',
          valueColor: const Color(0xFF111827),
        ),
        if (product.supplierName != null &&
            product.supplierName!.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildStatRow(
            icon: Icons.local_shipping_outlined,
            label: 'Supplier',
            value: product.supplierName!,
            valueColor: const Color(0xFF111827),
          ),
        ],
        const SizedBox(height: 16),

        // AI Suggestion Box
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB).withOpacity(0.6),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'AI INSIGHT',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFFB45309),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'ThreadStock AI will generate replenishment recommendations after sufficient sales and inventory history is available.',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  height: 1.4,
                  color: const Color(0xFF451A03),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDrawerVariantsList(InventoryProductRow product) {
    final canManage = AuthorizationService.instance.can('inventory.manage');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Variants (${product.variants.length})',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E293B),
              ),
            ),
            OutlinedButton.icon(
              onPressed: canManage
                  ? () => _openAddVariantDialog(product)
                  : null,
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('Add Variant'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB45309),
                side: const BorderSide(color: Color(0xFFD97706)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (product.variants.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.style_outlined,
                    size: 28,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No variants configured',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This product does not have any variants saved yet.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          for (final v in product.variants)
            Builder(
              builder: (context) {
                final variantDesc = [
                  v.color,
                  v.size,
                ].where((s) => s != null && s.isNotEmpty).join(' / ');

                return InkWell(
                  onTap: () => _switchGalleryToVariant(product, v),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 10,
                    ),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (variantDesc.isNotEmpty)
                              Text(
                                variantDesc,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1E293B),
                                ),
                              ),
                            Text(
                              v.sku,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            if (v.barcode != null && v.barcode!.isNotEmpty)
                              Text(
                                'Barcode: ${v.barcode}',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '₹${(v.retailPriceCents / 100).toStringAsFixed(0)}',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF111827),
                              ),
                            ),
                            Text(
                              v.status,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: v.status.toLowerCase() == 'active'
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFF6B7280),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _buildDrawerActivity(InventoryProductRow product) {
    return _ProductActivityTimelineWidget(
      product: product,
      businessId: widget.businessId,
    );
  }

  Widget _buildDrawerTab(String label, int index) {
    final isActive = _selectedTabIndex == index;
    return InkWell(
      onTap: () => setState(() => _selectedTabIndex = index),
      child: Container(
        padding: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? const Color(0xFFD97706) : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? const Color(0xFF111827) : const Color(0xFF6B7280),
          ),
        ),
      ),
    );
  }

  Widget _buildStatRow({
    required IconData icon,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: const Color(0xFF6B7280)),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          textAlign: TextAlign.end,
          maxLines: 1,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  Widget _buildLowStockThresholdSection(InventoryProductRow product) {
    final effectiveThresh = product.variants.length == 1
        ? ProductInventorySummary.resolveEffectiveThreshold(
            variantThreshold: product.variants.first.lowStockThreshold,
            productThreshold: product.lowStockThreshold,
          )
        : product.lowStockThreshold;
    final isConfigured = effectiveThresh != null;
    final isLowStock = ProductInventorySummary.isLowStock(
      availableQty: product.available,
      effectiveThreshold: effectiveThresh,
      trackStockLevels: product.trackStockLevels,
    );

    if (isLowStock) {
      return Container(
        key: const ValueKey('low_stock_operational_alert'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Low Stock',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
                OutlinedButton(
                  key: const ValueKey('edit_low_stock_threshold_btn'),
                  onPressed: () => _openLowStockThresholdDialog(product),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF78350F),
                    side: const BorderSide(color: Color(0xFFFCD34D)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: const Size(0, 26),
                    textStyle: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  child: const Text('Edit'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${product.available} units available • Threshold $effectiveThresh',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF92400E),
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              key: const ValueKey('replenish_stock_btn'),
              onPressed: () => _handleReplenish(product),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 14),
              label: const Text('Replenish'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 32),
                textStyle: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 15,
                  color: Color(0xFF6B7280),
                ),
                const SizedBox(width: 8),
                Text(
                  'Low Stock Threshold',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isConfigured ? '$effectiveThresh units' : 'Not configured',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isConfigured
                    ? const Color(0xFF111827)
                    : const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: ValueKey(
                isConfigured
                    ? 'edit_low_stock_threshold_btn'
                    : 'set_low_stock_threshold_btn',
              ),
              onPressed: () => _openLowStockThresholdDialog(product),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF374151),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: const Size(0, 26),
                textStyle: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(isConfigured ? 'Edit' : 'Set Threshold'),
            ),
          ],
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
                                    _loadData();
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

  // Bottom Card 1: Inventory Insights
  Widget _buildInventoryInsightsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFFBF4EB),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.bar_chart_rounded,
              size: 20,
              color: Color(0xFFB45309),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Inventory Insights',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Inventory analytics will generate automatically as sales and stock movements are recorded.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF4B5563),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton(
            onPressed: _showAiProductInsightsModal,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB45309),
              side: const BorderSide(color: Color(0xFFD97706)),
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 34),
              textStyle: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('View Insights →'),
          ),
        ],
      ),
    );
  }

  // Bottom Card 2: Quick Actions
  Widget _buildQuickActionsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bolt_rounded,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 6),
              Text(
                'Quick Actions',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: OutlinedButton.icon(
                    onPressed: _generateInventoryReport,
                    icon: const Icon(Icons.description_outlined, size: 14),
                    label: const Text(
                      'Generate Report',
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: OutlinedButton.icon(
                    onPressed: _showBulkUpdateModal,
                    icon: const Icon(Icons.file_upload_outlined, size: 14),
                    label: const Text(
                      'Bulk Update',
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedStatus = 'Low Stock';
                      });
                    },
                    icon: const Icon(
                      Icons.warning_amber_rounded,
                      size: 14,
                      color: Color(0xFFD97706),
                    ),
                    label: const Text(
                      'Low Stock Alerts',
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductActivityTimelineWidget extends StatefulWidget {
  final InventoryProductRow product;
  final String? businessId;

  const _ProductActivityTimelineWidget({
    required this.product,
    this.businessId,
  });

  @override
  State<_ProductActivityTimelineWidget> createState() =>
      _ProductActivityTimelineWidgetState();
}

class _ProductActivityTimelineWidgetState
    extends State<_ProductActivityTimelineWidget> {
  late Future<List<ProductActivityEvent>> _activityFuture;

  @override
  void initState() {
    super.initState();
    _loadActivity();
    ReportingRefreshCoordinator.instance.addListener(_onDataChanged);
    InventoryChangeNotifier.instance.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    ReportingRefreshCoordinator.instance.removeListener(_onDataChanged);
    InventoryChangeNotifier.instance.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() {
    if (mounted) {
      setState(() {
        _loadActivity();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _ProductActivityTimelineWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product.id != widget.product.id) {
      _loadActivity();
    }
  }

  void _loadActivity() {
    _activityFuture = ProductActivityService.instance.getProductActivity(
      productId: widget.product.id,
      productName: widget.product.name,
      variants: widget.product.variants,
      businessId: widget.businessId,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ProductActivityEvent>>(
      future: _activityFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
          );
        }

        final events = snapshot.data ?? [];
        if (events.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 28,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No recent activity',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Activity history will appear here once inventory adjustments or sales occur.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final dateFormat = DateFormat('MMM d, yyyy • HH:mm');

        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: events.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final ev = events[index];
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFBFBFB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF1F5F9)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: ev.badgeBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Icon(ev.icon, size: 15, color: ev.iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              ev.title,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF111827),
                              ),
                            ),
                            if (ev.referenceId != null &&
                                ev.referenceId!.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  ev.referenceId!,
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ev.variantDescription,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF4B5563),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              ev.detail,
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: ev.iconColor,
                              ),
                            ),
                            Text(
                              dateFormat.format(ev.timestamp),
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
