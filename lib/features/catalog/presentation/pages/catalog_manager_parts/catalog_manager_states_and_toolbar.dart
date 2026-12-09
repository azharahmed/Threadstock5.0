// ignore_for_file: deprecated_member_use, unused_element_parameter, use_build_context_synchronously
part of '../catalog_manager_page.dart';

extension _CatalogManagerStatesAndToolbar on _CatalogManagerPageState {
  void _onInventoryChanged() {
    _loadData();
  }

  void _onBusinessOrLocationChanged() {
    _loadData();
  }

  void _handleTabChanged() {
    if (!_tabController.indexIsChanging) {
      final newTab = CatalogTab.values[_tabController.index];
      if (_activeTab != newTab) {
        _updateState(() {
          _activeTab = newTab;
          _selectedCategory = null;
          _selectedBrand = null;
          _selectedCollection = null;
        });
        widget.onTabChanged?.call(newTab);
      }
    }
  }

  void _onDataChanged() {
    if (mounted) {
      _updateState(() {});
    }
  }

  Future<void> _loadData() async {
    _updateState(() => _isLoading = true);
    try {
      final bizId = CurrentBusinessService.instance.currentBusinessId;
      await Future.wait([
        _categoryProvider.loadCategories(businessId: bizId, forceRefresh: true),
        _brandProvider.loadBrands(businessId: bizId, forceRefresh: true),
        _collectionProvider.loadCollections(
          businessId: bizId,
          forceRefresh: true,
        ),
        _attributeProvider.loadAttributes(
          businessId: bizId,
          forceRefresh: true,
        ),
      ]);
      final productsList = await ProductRepository().getProducts(
        businessId: bizId,
      );
      final productIds = productsList.map((p) => p.id).toList();
      final variantCounts = await ProductRepository()
          .getVariantCountsByProductId(productIds);
      final summaries = await InventoryRepository()
          .getProductInventorySummaries(
            businessId: bizId,
            locationId: CurrentBusinessService.instance.currentLocationId,
            preloadedProducts: productsList,
          );
      final locs = await LocationRepository().getLocations(businessId: bizId);
      if (mounted) {
        _updateState(() {
          _products = productsList;
          _productVariantCounts = variantCounts;
          _inventorySummaries = summaries;
          _locations = locs;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        _updateState(() => _isLoading = false);
      }
    }
  }

  String _fmt(int n) {
    if (n >= 1000) {
      final s = n.toString();
      return '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
    }
    return n.toString();
  }

  String _fmtDate(DateTime? d) {
    if (d == null) return '—';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  List<_CategoryItem> get _categoryItems {
    final query = _searchController.text.trim().toLowerCase();
    final rawCats = _categoryProvider.categories;

    final items = rawCats.map((cat) {
      final categoryProducts = _products
          .where((p) => p.categoryId == cat.id)
          .toList();
      final productCount = categoryProducts.length;
      final variantCount = categoryProducts.fold<int>(
        0,
        (sum, p) => sum + (_productVariantCounts[p.id] ?? 0),
      );
      return _CategoryItem(
        id: cat.id,
        name: cat.name,
        products: productCount,
        variants: variantCount,
        isActive: true,
        createdOn: cat.createdAt,
        lastUpdated: cat.updatedAt ?? cat.createdAt,
      );
    }).toList();

    if (query.isEmpty) return items;
    return items.where((c) => c.name.toLowerCase().contains(query)).toList();
  }

  List<ProductCollection> get _collectionItems {
    final query = _searchController.text.trim().toLowerCase();
    final rawCollections = _collectionProvider.collections;
    if (query.isEmpty) return rawCollections;
    return rawCollections
        .where(
          (c) =>
              c.name.toLowerCase().contains(query) ||
              (c.season != null && c.season!.toLowerCase().contains(query)),
        )
        .toList();
  }

  List<Brand> get _brandItems {
    final query = _searchController.text.trim().toLowerCase();
    final rawBrands = _brandProvider.brands;
    if (query.isEmpty) return rawBrands;
    return rawBrands
        .where((b) => b.name.toLowerCase().contains(query))
        .toList();
  }

  List<ProductAttributeDefinition> get _attributeItems {
    final query = _searchController.text.trim().toLowerCase();
    final rawAttrs = _attributeProvider.attributes;
    if (query.isEmpty) return rawAttrs;
    return rawAttrs
        .where(
          (a) =>
              a.name.toLowerCase().contains(query) ||
              a.dataType.toLowerCase().contains(query) ||
              a.appliesTo.toLowerCase().contains(query),
        )
        .toList();
  }

  Widget _buildHeader() {
    String actionLabel = '+ Add Category';
    VoidCallback? onAction = _showAddCategoryDialog;
    if (_activeTab == CatalogTab.brands) {
      actionLabel = '+ Add Brand';
      onAction = _showAddBrandDialog;
    } else if (_activeTab == CatalogTab.collections) {
      actionLabel = '+ Add Collection';
      onAction = () => _showAddCollectionDialog();
    } else if (_activeTab == CatalogTab.attributes) {
      actionLabel = '+ Add Attribute';
      onAction = _showAddAttributeDialog;
    }

    final hasCategories = _categoryProvider.categories.isNotEmpty;
    final showTopCta = _activeTab != CatalogTab.categories || hasCategories;

    return Row(
      children: [
        Expanded(
          child: Text(
            'Catalog Manager',
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
              letterSpacing: -0.4,
            ),
          ),
        ),
        if (showTopCta)
          GestureDetector(
            onTap: onAction,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                actionLabel,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTabBar() {
    final tabs = ['Categories', 'Collections', 'Brands', 'Attributes'];
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List.generate(tabs.length, (i) {
            final active = _tabController.index == i;
            return GestureDetector(
              onTap: () {
                _tabController.animateTo(i);
                _updateState(() {
                  _activeTab = CatalogTab.values[i];
                  _selectedCategory = null;
                  _selectedBrand = null;
                });
                widget.onTabChanged?.call(CatalogTab.values[i]);
              },
              child: Container(
                padding: const EdgeInsets.only(bottom: 10, right: 24),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: active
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
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active
                        ? const Color(0xFF111827)
                        : const Color(0xFF6B7280),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: Color(0xFFBA8A55),
          strokeWidth: 2.5,
        ),
      );
    }

    switch (_activeTab) {
      case CatalogTab.categories:
        return _buildCategoriesTab();
      case CatalogTab.collections:
        return _buildCollectionsTab();
      case CatalogTab.brands:
        return _buildBrandsTab();
      case CatalogTab.attributes:
        return _buildAttributesTab();
    }
  }

  Widget _buildEmptyCatalogState({
    required String title,
    required String subtitle,
    required IconData icon,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFFBF8F4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEADBCA)),
              ),
              child: Icon(icon, color: const Color(0xFFBA8A55), size: 28),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                  height: 1.4,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF181513),
                  side: const BorderSide(color: Color(0xFFDECDB9)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoriesSkeleton() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 16),
          for (int i = 0; i < 3; i++) ...[
            Container(
              height: 42,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFF3F4F6)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 36,
              color: Color(0xFFDC2626),
            ),
            const SizedBox(height: 12),
            Text(
              'Unable to load categories',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              error,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _loadData,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF111827),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
              ),
              child: Text(
                'Retry',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrueEmptyCategoriesState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFFBF8F4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEADBCA)),
              ),
              child: const Icon(
                Icons.category_outlined,
                color: Color(0xFFBA8A55),
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No categories yet',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                'Create categories to organize your product catalog.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _showAddCategoryDialog,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
              child: Text(
                '+ Add Category',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 36,
              color: Color(0xFF9CA3AF),
            ),
            const SizedBox(height: 12),
            Text(
              'No categories match your search.',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF374151),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try a different search term or clear the filter.',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF6B7280),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoriesTab() {
    if (_isLoading) {
      return _buildCategoriesSkeleton();
    }

    if (_categoryProvider.error != null &&
        _categoryProvider.categories.isEmpty) {
      return _buildErrorState(_categoryProvider.error!);
    }

    if (_categoryProvider.categories.isEmpty) {
      return _buildTrueEmptyCategoriesState();
    }

    final items = _categoryItems;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildToolbar('Product Categories', 'Search categories...'),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          LayoutBuilder(
            builder: (context, constraints) {
              final double tableWidth = constraints.maxWidth < 620
                  ? 620
                  : constraints.maxWidth;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: tableWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTableHeader(
                        columns: [
                          'Products',
                          'Variants',
                          'Status',
                          'Updated',
                          'Actions',
                        ],
                      ),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      if (items.isEmpty)
                        _buildSearchEmptyState()
                      else
                        ...items.map((c) => _buildCategoryRow(c)),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBrandsTab() {
    final items = _brandItems;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildToolbar('Brand Directory', 'Search brands...'),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          _buildTableHeader(
            columns: ['Products', 'Created', 'Status', 'Actions'],
          ),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          if (items.isEmpty)
            _buildEmptyCatalogState(
              title: 'No brands found',
              subtitle:
                  'Add a brand to associate with your products and purchase orders.',
              icon: Icons.branding_watermark_outlined,
              actionLabel: '+ Add Brand',
              onAction: _showAddBrandDialog,
            )
          else
            ...items.map((b) => _buildBrandRow(b)),
        ],
      ),
    );
  }

  Widget _buildCollectionsTab() {
    final items = _collectionItems;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildToolbar('Collections Directory', 'Search collections...'),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          _buildTableHeader(
            columns: ['Season', 'Products', 'Status', 'Actions'],
          ),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          if (items.isEmpty)
            _buildEmptyCatalogState(
              title: 'No collections yet',
              subtitle:
                  'Group products into seasonal drops or thematic lines.',
              icon: Icons.auto_awesome_motion_outlined,
              actionLabel: '+ Add Collection',
              onAction: () => _showAddCollectionDialog(),
            )
          else
            ...items.map((c) => _buildCollectionRow(c)),
        ],
      ),
    );
  }

  Widget _buildAttributesTab() {
    final items = _attributeItems;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildToolbar('Custom Attributes', 'Search attributes...'),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          _buildTableHeader(
            columns: ['Type', 'Applies To', 'Required', 'Status'],
          ),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          if (items.isEmpty)
            _buildEmptyCatalogState(
              title: 'No custom attributes configured yet',
              subtitle:
                  'Define attributes like fabric weight, weave, or sleeve length.',
              icon: Icons.tune_rounded,
              actionLabel: '+ Add Attribute',
              onAction: _showAddAttributeDialog,
            )
          else
            ...items.map((a) => _buildAttributeRow(a)),
        ],
      ),
    );
  }

  Widget _buildToolbar(String title, String hint) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  const Icon(Icons.search, size: 16, color: Color(0xFF9CA3AF)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (_) => _updateState(() {}),
                      decoration: InputDecoration(
                        hintText: hint,
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF111827),
                      ),
                    ),
                  ),
                  if (_searchController.text.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _searchController.clear();
                        _updateState(() {});
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: Color(0xFF9CA3AF),
                        ),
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

  Widget _hdr(String label) {
    double width = 85;
    if (label == 'Updated') width = 95;
    if (label == 'Actions') width = 60;
    return SizedBox(
      width: width,
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF6B7280),
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
