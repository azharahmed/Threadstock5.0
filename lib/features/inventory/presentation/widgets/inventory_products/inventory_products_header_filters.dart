// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../inventory_products_view.dart';

extension _InventoryProductsHeaderFilters on _InventoryProductsViewState {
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
    _updateState(() {
      _selectedCategoryId = 'all';
      _selectedCategory = 'All Categories';
      _selectedSupplierId = 'all';
      _selectedSupplier = 'All Suppliers';
      _selectedStatus = 'All Statuses';
      _selectedSeason = 'All Seasons';
    });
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
      _updateState(() {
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
    _updateState(() {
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
              final pendingPathsByProduct = <String, String>{};
              for (final row in mediaRows as List) {
                final pid = row['product_id'] as String?;
                final sp = row['storage_path'] as String?;
                if (pid != null &&
                    sp != null &&
                    sp.isNotEmpty &&
                    !productImages.containsKey(pid) &&
                    !pendingPathsByProduct.containsKey(pid)) {
                  pendingPathsByProduct[pid] = sp;
                }
              }
              if (pendingPathsByProduct.isNotEmpty) {
                final signedUrls = await SignedMediaUrlService.instance
                    .resolveUrls(
                      client: sb,
                      storagePaths: pendingPathsByProduct.values,
                    );
                for (final entry in pendingPathsByProduct.entries) {
                  final resolvedUrl = signedUrls[entry.value];
                  if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
                    productImages[entry.key] = resolvedUrl;
                  }
                }
              }
            }
          }
        }
      } catch (e) {
        AppLogger.warn('InventoryProductsView', 'media lookup fallback: $e');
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

        _updateState(() {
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
      AppLogger.warn('InventoryProductsView', 'Error loading inventory products: $e');
      if (mounted && loadToken == _inventoryLoadToken) {
        if (loadGeneration !=
                CurrentBusinessService.instance.locationGeneration ||
            authGeneration != AuthService.authGeneration ||
            authUserId != AuthService.instance.currentUser?.id ||
            authorizationContextGeneration !=
                _authorizationContextGeneration) {
          return;
        }
        _updateState(() {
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
    _updateState(() {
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
              _updateState(() {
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
            onChanged: (val) => _updateState(() => _selectedSeason = val!),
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
            onChanged: (val) => _updateState(() => _selectedStatus = val!),
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Supplier',
            value: _selectedSupplier,
            items: _suppliers,
            onChanged: (val) {
              if (val == null) return;
              _updateState(() {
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
                _updateState(() {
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
      _updateState(() {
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
        _updateState(() {
          _focusedProductMedia = ProductMediaRepository.instance
              .getMediaForProduct(productId, businessId: businessId);
        });
      }
    }
  }

  void _selectProductForViewing(String productId) {
    _updateState(() {
      _focusedProductId = productId;
      _selectedGalleryImageIndex = 0;
    });
    _loadFocusedProductGallery(productId);
  }

  void _toggleProductCheckbox(String productId) {
    _updateState(() {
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
    _updateState(() {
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
    _updateState(() {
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
        _updateState(() {
          _selectedGalleryImageIndex = idx;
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

  Future<void> _handleEnableTracking(InventoryProductRow product) async {
    try {
      final repo = widget.productRepository ?? ProductRepository();
      final fullProd = await repo.getProduct(product.id);
      if (fullProd != null) {
        await repo.updateProduct(fullProd.copyWith(trackStockLevels: true));
        unawaited(_loadData());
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
}
