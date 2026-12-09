// ignore_for_file: deprecated_member_use, unused_element_parameter
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../../inventory/data/inventory_repository.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/product_repository.dart';
import '../../../inventory/domain/models/brand.dart';
import '../../../inventory/domain/models/product.dart';
import '../../../inventory/domain/models/product_collection.dart';
import '../../../inventory/domain/models/product_inventory_summary.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../../inventory/presentation/providers/brand_provider.dart';
import '../../../inventory/presentation/providers/category_provider.dart';
import '../../../inventory/presentation/providers/collection_provider.dart';
import '../../../inventory/presentation/widgets/create_new_product_view.dart';
import '../../domain/models/product_attribute_definition.dart';
import '../providers/product_attribute_provider.dart';

// ─── Data models ──────────────────────────────────────────────────────────────

enum CatalogTab { categories, collections, brands, attributes }

class _CategoryItem {
  final String id;
  final String name;
  final int products;
  final int variants;
  final bool isActive;
  final List<_CategoryItem> children;
  final String? description;
  final String? parent;
  final DateTime? createdOn;
  final DateTime? lastUpdated;

  const _CategoryItem({
    required this.id,
    required this.name,
    required this.products,
    required this.variants,
    this.isActive = true,
    this.children = const [],
    this.description,
    this.parent,
    this.createdOn,
    this.lastUpdated,
  });
}

// ─── Page ─────────────────────────────────────────────────────────────────────

class CatalogManagerPage extends StatefulWidget {
  final CatalogTab initialTab;
  final ValueChanged<CatalogTab>? onTabChanged;
  final void Function(String title)? onTitleChanged;

  const CatalogManagerPage({
    super.key,
    this.initialTab = CatalogTab.categories,
    this.onTabChanged,
    this.onTitleChanged,
  });

  @override
  State<CatalogManagerPage> createState() => _CatalogManagerPageState();
}

class _CatalogManagerPageState extends State<CatalogManagerPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late CatalogTab _activeTab;
  _CategoryItem? _selectedCategory;
  Brand? _selectedBrand;
  ProductCollection? _selectedCollection;
  final TextEditingController _searchController = TextEditingController();
  late final CategoryProvider _categoryProvider;
  late final BrandProvider _brandProvider;
  late final CollectionProvider _collectionProvider;
  late final ProductAttributeProvider _attributeProvider;
  List<Product> _products = [];
  Map<String, int> _productVariantCounts = {};
  Map<String, ProductInventorySummary> _inventorySummaries = {};
  List<StockLocation> _locations = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.index,
    );
    _tabController.addListener(_handleTabChanged);

    _categoryProvider = CategoryProvider.shared;
    _brandProvider = BrandProvider.shared;
    _collectionProvider = CollectionProvider.shared;
    _attributeProvider = ProductAttributeProvider.shared;

    _categoryProvider.addListener(_onDataChanged);
    _brandProvider.addListener(_onDataChanged);
    _collectionProvider.addListener(_onDataChanged);
    _attributeProvider.addListener(_onDataChanged);
    InventoryChangeNotifier.instance.addListener(_onInventoryChanged);
    CurrentBusinessService.instance.addListener(_onBusinessOrLocationChanged);

    _loadData();
  }

  void _onInventoryChanged() {
    _loadData();
  }

  void _onBusinessOrLocationChanged() {
    _loadData();
  }

  @override
  void didUpdateWidget(covariant CatalogManagerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab &&
        _tabController.index != widget.initialTab.index) {
      _activeTab = widget.initialTab;
      _tabController.index = widget.initialTab.index;
      _selectedCategory = null;
      _selectedBrand = null;
      _selectedCollection = null;
    }
  }

  void _handleTabChanged() {
    if (!_tabController.indexIsChanging) {
      final newTab = CatalogTab.values[_tabController.index];
      if (_activeTab != newTab) {
        setState(() {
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
      setState(() {});
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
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
        setState(() {
          _products = productsList;
          _productVariantCounts = variantCounts;
          _inventorySummaries = summaries;
          _locations = locs;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    _categoryProvider.removeListener(_onDataChanged);
    _brandProvider.removeListener(_onDataChanged);
    _collectionProvider.removeListener(_onDataChanged);
    _attributeProvider.removeListener(_onDataChanged);
    InventoryChangeNotifier.instance.removeListener(_onInventoryChanged);
    CurrentBusinessService.instance.removeListener(_onBusinessOrLocationChanged);
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    return DesktopContentConstraint(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTablet =
              constraints.maxWidth >= 720 && constraints.maxWidth < 1000;
          final isMobile = constraints.maxWidth < 720;

          final hasActiveInspector =
              (_selectedCategory != null &&
                  _activeTab == CatalogTab.categories) ||
              (_selectedBrand != null && _activeTab == CatalogTab.brands);

          final double? inspectorWidth =
              isMobile ? null : (isTablet ? 280.0 : 320.0);

          Widget inspectorWidget = const SizedBox.shrink();
          if (_selectedCategory != null &&
              _activeTab == CatalogTab.categories) {
            inspectorWidget = _buildCategoryInspectorPanel(
              _selectedCategory!,
              width: inspectorWidth,
            );
          } else if (_selectedBrand != null &&
              _activeTab == CatalogTab.brands) {
            inspectorWidget = _buildBrandInspectorPanel(
              _selectedBrand!,
              width: inspectorWidth,
            );
          }

          final mainContent = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildHeader(),
              const SizedBox(height: 4),
              Text(
                'Organize your product catalog with categories, collections, brands and attributes.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 20),
              _buildTabBar(),
              const SizedBox(height: 16),
              _buildTabContent(),
            ],
          );

          return SingleChildScrollView(
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      mainContent,
                      if (hasActiveInspector) ...[
                        const SizedBox(height: 16),
                        inspectorWidget,
                      ],
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: mainContent),
                      if (hasActiveInspector) ...[
                        SizedBox(width: isTablet ? 16 : 20),
                        inspectorWidget,
                      ],
                    ],
                  ),
          );
        },
      ),
    );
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
                setState(() {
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
                      onChanged: (_) => setState(() {}),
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
                        setState(() {});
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

  Widget _buildTableHeader({required List<String> columns}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          const SizedBox(width: 4),
          const Icon(
            Icons.folder_outlined,
            size: 16,
            color: Colors.transparent,
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Text(
              'Category',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
                letterSpacing: 0.3,
              ),
            ),
          ),
          for (final col in columns) _hdr(col),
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

  Widget _buildCategoryRow(_CategoryItem cat, {int depth = 0}) {
    final isSelected = _selectedCategory?.id == cat.id;

    return Column(
      children: [
        ThreadStockHoverRow(
          rowId: cat.id,
          isSelected: isSelected,
          showLeftAccent: true,
          onTap: () => setState(() => _selectedCategory = cat),
          child: Container(
            padding: EdgeInsets.only(
              left: 16.0 + depth * 20,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 4),
                const Icon(
                  Icons.folder_outlined,
                  size: 18,
                  color: Color(0xFFF59E0B),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Text(
                    cat.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Text(
                    _fmt(cat.products),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Text(
                    _fmt(cat.variants),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: cat.isActive
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: cat.isActive
                              ? const Color(0xFFBBF7D0)
                              : const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: Text(
                        cat.isActive ? 'Active' : 'Inactive',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: cat.isActive
                              ? const Color(0xFF059669)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 95,
                  child: Text(
                    cat.lastUpdated != null
                        ? _fmtDate(cat.lastUpdated)
                        : '—',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (action) {
                      if (action == 'edit') {
                        _showEditCategoryDialog(cat);
                      } else if (action == 'delete') {
                        _handleDeleteCategory(cat, cat.products);
                      } else if (action == 'select') {
                        setState(() => _selectedCategory = cat);
                      }
                    },
                    itemBuilder: (_) => [
                      _popupItem(
                        'Inspect Category',
                        Icons.visibility_outlined,
                        value: 'select',
                      ),
                      _popupItem('Edit', Icons.edit_outlined, value: 'edit'),
                      _popupItem(
                        'Delete',
                        Icons.delete_outline_rounded,
                        value: 'delete',
                        destructive: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBrandRow(Brand brand) {
    final isSelected = _selectedBrand?.id == brand.id;
    final productCount = _products.where((p) => p.brandId == brand.id).length;

    return Column(
      children: [
        ThreadStockHoverRow(
          isSelected: isSelected,
          onTap: () => setState(() => _selectedBrand = brand),
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.branding_watermark_outlined,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    brand.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmt(productCount),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmtDate(brand.createdAt),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (_) {},
                    itemBuilder: (_) => [
                      _popupItem('View Products', Icons.inventory_2_outlined),
                      _popupItem('Edit', Icons.edit_outlined),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCollectionRow(ProductCollection collection) {
    final isSelected = _selectedCollection?.id == collection.id;
    final productCount = _products
        .where((p) => p.collectionId == collection.id)
        .length;

    return Column(
      children: [
        ThreadStockHoverRow(
          isSelected: isSelected,
          onTap: () => setState(() => _selectedCollection = collection),
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.auto_awesome_motion_outlined,
                  size: 18,
                  color: Color(0xFF6366F1),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    collection.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    collection.season?.isNotEmpty == true
                        ? collection.season!
                        : '—',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmt(productCount),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (val) {
                      if (val == 'Edit Collection') {
                        _showAddCollectionDialog(collection);
                      } else if (val == 'Delete') {
                        _showDeleteCollectionConfirmation(collection);
                      } else if (val == 'View Products') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Collection "${collection.name}" contains $productCount products',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      _popupItem('View Products', Icons.inventory_2_outlined),
                      _popupItem('Edit Collection', Icons.edit_outlined),
                      _popupItem(
                        'Delete',
                        Icons.delete_outline,
                        destructive: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAttributeRow(ProductAttributeDefinition attr) {
    return Column(
      children: [
        ThreadStockHoverRow(
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: Color(0xFF0D9488),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    attr.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      attr.dataType.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF4B5563),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    attr.appliesTo == 'variant' ? 'Variant' : 'Product',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    attr.required ? 'Yes' : 'No',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: attr.required
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: attr.required
                          ? const Color(0xFFD97706)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  PopupMenuItem<String> _popupItem(
    String label,
    IconData icon, {
    bool destructive = false,
    String? value,
  }) {
    return PopupMenuItem(
      value: value ?? label,
      child: Row(
        children: [
          Icon(
            icon,
            size: 16,
            color: destructive
                ? const Color(0xFFEF4444)
                : const Color(0xFF6B7280),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: destructive
                  ? const Color(0xFFEF4444)
                  : const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inspectorSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF6B7280),
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _inspectorMetricRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF4B5563),
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: valueColor ?? const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCategoryInspectorState(_CategoryItem cat) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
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
              const Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '0 Products  •  0 Variants',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'This category currently has no products.',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 14),
            label: Text(
              'Add Product',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (ctx) => Scaffold(
                    body: CreateNewProductView(
                      onBack: () => Navigator.of(ctx).pop(),
                      onPublishSuccess: (_) {
                        Navigator.of(ctx).pop();
                        _loadData();
                      },
                    ),
                  ),
                ),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF181513),
              side: const BorderSide(color: Color(0xFFDECDB9)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductPreviewTile(Product p) {
    final vCount = _productVariantCounts[p.id] ?? 0;
    final summary = _inventorySummaries[p.id];

    Color badgeBg = const Color(0xFFF3F4F6);
    Color badgeFg = const Color(0xFF4B5563);
    String statusText = '—';

    if (summary != null) {
      switch (summary.stockStatus) {
        case StockStatus.inStock:
          badgeBg = const Color(0xFFECFDF5);
          badgeFg = const Color(0xFF059669);
          statusText = 'In Stock';
          break;
        case StockStatus.lowStock:
          badgeBg = const Color(0xFFFFFBEB);
          badgeFg = const Color(0xFFD97706);
          statusText = 'Low Stock';
          break;
        case StockStatus.outOfStock:
          badgeBg = const Color(0xFFFEF2F2);
          badgeFg = const Color(0xFFDC2626);
          statusText = 'Out of Stock';
          break;
        case StockStatus.trackingDisabled:
          badgeBg = const Color(0xFFF3F4F6);
          badgeFg = const Color(0xFF6B7280);
          statusText = 'Untracked';
          break;
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 15,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1F2937),
                  ),
                ),
                Text(
                  '$vCount ${vCount == 1 ? 'variant' : 'variants'}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              statusText,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: badgeFg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showEditCategoryDialog(_CategoryItem cat) {
    final controller = TextEditingController(text: cat.name);
    String? error;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Edit Category',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Category Name',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'e.g. Shirts, Outerwear, Knitwear',
                  hintStyle: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF9CA3AF),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = controller.text.trim();
                      if (name.isEmpty) {
                        setDialogState(() => error = 'Enter a category name.');
                        return;
                      }
                      setDialogState(() {
                        isSaving = true;
                        error = null;
                      });
                      try {
                        await _categoryProvider.updateCategory(
                          id: cat.id,
                          name: name,
                        );
                        if (mounted && ctx.mounted) {
                          Navigator.of(ctx).pop();
                          await _loadData();
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          error = e.toString().replaceFirst('Exception: ', '');
                        });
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
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Text(
                      'Save',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _handleDeleteCategory(_CategoryItem cat, int productCount) {
    if (productCount > 0) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
              const SizedBox(width: 8),
              Text(
                'Cannot Delete Category',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          content: Text(
            'This category currently has $productCount ${productCount == 1 ? 'product' : 'products'} assigned. Reassign or remove all products before deleting this category.',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF4B5563),
              height: 1.4,
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Understood',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        title: Text(
          'Delete Category',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
        content: Text(
          'Are you sure you want to delete "${cat.name}"? This action cannot be undone.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await _categoryProvider.deleteCategory(id: cat.id);
                if (mounted) {
                  setState(() {
                    if (_selectedCategory?.id == cat.id) {
                      _selectedCategory = null;
                    }
                  });
                  await _loadData();
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to delete category: $e')),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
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
  }

  Widget _buildCategoryInspectorPanel(
    _CategoryItem cat, {
    double? width,
  }) {
    // Resolve live category data if present
    final liveCat = _categoryItems.firstWhere(
      (c) => c.id == cat.id,
      orElse: () => cat,
    );

    final categoryProducts = _products
        .where((p) => p.categoryId == liveCat.id)
        .toList();
    final productCount = categoryProducts.length;
    final variantCount = categoryProducts.fold<int>(
      0,
      (sum, p) => sum + (_productVariantCounts[p.id] ?? 0),
    );
    final distinctSuppliers = categoryProducts
        .map((p) => p.supplierId)
        .where((s) => s != null && s.isNotEmpty)
        .toSet()
        .length;

    // Location context
    final currentLocationId = CurrentBusinessService.instance.currentLocationId;
    final currentLocation = _locations.cast<StockLocation?>().firstWhere(
      (l) => l?.id == currentLocationId,
      orElse: () => null,
    );
    final String locationName = currentLocation?.name ??
        (currentLocationId == null || currentLocationId == 'all'
            ? 'All Locations'
            : 'Current Location');

    // Aggregate location inventory
    int availableUnits = 0;
    int lowStockCount = 0;
    int outOfStockCount = 0;
    for (final p in categoryProducts) {
      final summary = _inventorySummaries[p.id];
      if (summary != null) {
        availableUnits += summary.availableQty;
        if (summary.stockStatus == StockStatus.lowStock) {
          lowStockCount++;
        } else if (summary.stockStatus == StockStatus.outOfStock) {
          outOfStockCount++;
        }
      }
    }

    return Container(
      width: width ?? double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Category Inspector',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 16),
                  color: const Color(0xFF9CA3AF),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  splashRadius: 16,
                  onPressed: () => setState(() => _selectedCategory = null),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFBF8F4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFEADBCA)),
                      ),
                      child: const Icon(
                        Icons.folder_outlined,
                        size: 20,
                        color: Color(0xFFBA8A55),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            liveCat.name,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF111827),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: liveCat.isActive
                                  ? const Color(0xFFECFDF5)
                                  : const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: liveCat.isActive
                                    ? const Color(0xFFBBF7D0)
                                    : const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Text(
                              liveCat.isActive ? 'Active' : 'Inactive',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: liveCat.isActive
                                    ? const Color(0xFF059669)
                                    : const Color(0xFF6B7280),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 14),

                // CATALOG INFORMATION
                _inspectorSectionHeader('CATALOG INFORMATION'),
                const SizedBox(height: 8),
                _inspectorMetricRow('Products', '$productCount'),
                _inspectorMetricRow('Variants', '$variantCount'),
                _inspectorMetricRow('Suppliers', '$distinctSuppliers'),
                if (liveCat.createdOn != null)
                  _inspectorMetricRow('Created', _fmtDate(liveCat.createdOn)),
                if (liveCat.lastUpdated != null)
                  _inspectorMetricRow('Updated', _fmtDate(liveCat.lastUpdated)),

                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 14),

                // INVENTORY OR EMPTY CATEGORY STATE
                if (productCount == 0 && variantCount == 0) ...[
                  _buildEmptyCategoryInspectorState(liveCat),
                ] else ...[
                  _inspectorSectionHeader(
                    'INVENTORY AT ${locationName.toUpperCase()}',
                  ),
                  const SizedBox(height: 8),
                  _inspectorMetricRow(
                    'Available Units',
                    _fmt(availableUnits),
                  ),
                  _inspectorMetricRow('Low Stock Products', '$lowStockCount'),
                  _inspectorMetricRow(
                    'Out of Stock Products',
                    '$outOfStockCount',
                  ),

                  if (categoryProducts.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: Color(0xFFF3F4F6)),
                    const SizedBox(height: 14),
                    _inspectorSectionHeader('PRODUCTS IN THIS CATEGORY'),
                    const SizedBox(height: 8),
                    ...categoryProducts
                        .take(4)
                        .map((p) => _buildProductPreviewTile(p)),
                    if (categoryProducts.length > 4) ...[
                      const SizedBox(height: 6),
                      Text(
                        '+ ${categoryProducts.length - 4} more products',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF6B7280),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ],

                const SizedBox(height: 16),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
                const SizedBox(height: 12),

                // ACTIONS: Edit & Delete
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 14),
                        label: Text(
                          'Edit Category',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () => _showEditCategoryDialog(liveCat),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF374151),
                          side: const BorderSide(color: Color(0xFFD1D5DB)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Color(0xFFEF4444),
                      ),
                      tooltip: productCount > 0
                          ? 'Cannot delete category with products'
                          : 'Delete Category',
                      onPressed:
                          () => _handleDeleteCategory(liveCat, productCount),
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

  Widget _buildBrandInspectorPanel(Brand brand, {double? width}) {
    final productCount = _products.where((p) => p.brandId == brand.id).length;

    return Container(
      width: width ?? double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Brand Inspector',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _selectedBrand = null),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.branding_watermark_outlined,
                      size: 22,
                      color: Color(0xFFBA8A55),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        brand.name,
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _iRow('TOTAL PRODUCTS', '${_fmt(productCount)} products'),
                if (brand.createdAt != null)
                  _iRow('CREATED ON', _fmtDate(brand.createdAt)),
                _iStatusRow('STATUS', true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9CA3AF),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iStatusRow(String label, bool active) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9CA3AF),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: active ? const Color(0xFFECFDF5) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active
                    ? const Color(0xFFBBF7D0)
                    : const Color(0xFFE5E7EB),
              ),
            ),
            child: Text(
              active ? 'Active' : 'Inactive',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: active
                    ? const Color(0xFF059669)
                    : const Color(0xFF6B7280),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAddCategoryDialog() {
    final controller = TextEditingController();
    String? error;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Add Category',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Category Name',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'e.g. Shirts, Outerwear, Knitwear',
                  hintStyle: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF9CA3AF),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = controller.text.trim();
                      if (name.isEmpty) {
                        setDialogState(() => error = 'Enter a category name.');
                        return;
                      }
                      setDialogState(() {
                        isSaving = true;
                        error = null;
                      });
                      try {
                        await _categoryProvider.createCategory(name: name);
                        if (mounted && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          error = e
                              .toString()
                              .replaceAll('Exception: ', '')
                              .replaceAll('StateError: ', '');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF111827),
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
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Save Category'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddBrandDialog() {
    final controller = TextEditingController();
    String? error;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Add Brand',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Brand Name',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'e.g. Studio Collection, ThreadStock Raw',
                  hintStyle: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF9CA3AF),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = controller.text.trim();
                      if (name.isEmpty) {
                        setDialogState(() => error = 'Enter a brand name.');
                        return;
                      }
                      setDialogState(() {
                        isSaving = true;
                        error = null;
                      });
                      try {
                        await _brandProvider.createBrand(name: name);
                        if (mounted && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          error = e
                              .toString()
                              .replaceAll('Exception: ', '')
                              .replaceAll('StateError: ', '');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF111827),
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
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Save Brand'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddCollectionDialog([ProductCollection? editCollection]) {
    final nameCtrl = TextEditingController(text: editCollection?.name ?? '');
    final seasonCtrl = TextEditingController(
      text: editCollection?.season ?? '',
    );
    String? error;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            editCollection == null ? 'Add Collection' : 'Edit Collection',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Collection Name *',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'e.g. Summer Essentials, FW26 Line',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF9CA3AF),
                    ),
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
                  'Season (optional)',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF374151),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: seasonCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. FW26, SS26, Core',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF9CA3AF),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFFEF4444),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final season = seasonCtrl.text.trim();
                      if (name.isEmpty) {
                        setDialogState(
                          () => error = 'Enter a collection name.',
                        );
                        return;
                      }
                      setDialogState(() {
                        isSaving = true;
                        error = null;
                      });
                      try {
                        if (editCollection == null) {
                          await _collectionProvider.createCollection(
                            name: name,
                            season: season.isNotEmpty ? season : null,
                          );
                        } else {
                          await _collectionProvider.updateCollection(
                            id: editCollection.id,
                            name: name,
                            season: season.isNotEmpty ? season : null,
                          );
                        }
                        if (mounted && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          error = e
                              .toString()
                              .replaceAll('Exception: ', '')
                              .replaceAll('StateError: ', '');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF111827),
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
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : Text(
                      editCollection == null
                          ? 'Create Collection'
                          : 'Save Changes',
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteCollectionConfirmation(ProductCollection collection) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Delete Collection',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
        content: Text(
          'Are you sure you want to delete "${collection.name}"? Products assigned to this collection will remain in the catalog.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF374151),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await _collectionProvider.deleteCollection(id: collection.id);
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to delete collection: $e')),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showAddAttributeDialog() {
    final nameCtrl = TextEditingController();
    final optionsCtrl = TextEditingController();
    String selectedType = 'text';
    String selectedAppliesTo = 'product';
    bool isRequired = false;
    String? error;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Add Custom Attribute',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attribute Name *',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'e.g. Fabric Weight, Weave, Sleeve Length',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF9CA3AF),
                      ),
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
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Type *',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF374151),
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: selectedType,
                              decoration: InputDecoration(
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'text',
                                  child: Text('Text'),
                                ),
                                DropdownMenuItem(
                                  value: 'number',
                                  child: Text('Number'),
                                ),
                                DropdownMenuItem(
                                  value: 'select',
                                  child: Text('Select'),
                                ),
                                DropdownMenuItem(
                                  value: 'multiselect',
                                  child: Text('Multi-select'),
                                ),
                                DropdownMenuItem(
                                  value: 'boolean',
                                  child: Text('Yes / No'),
                                ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(() => selectedType = val);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Applies To *',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF374151),
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: selectedAppliesTo,
                              decoration: InputDecoration(
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'product',
                                  child: Text('Product'),
                                ),
                                DropdownMenuItem(
                                  value: 'variant',
                                  child: Text('Variant'),
                                ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(() => selectedAppliesTo = val);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (selectedType == 'select' ||
                      selectedType == 'multiselect') ...[
                    const SizedBox(height: 14),
                    Text(
                      'Options (comma separated) *',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: optionsCtrl,
                      decoration: InputDecoration(
                        hintText: 'e.g. 180 GSM, 220 GSM, 280 GSM',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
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
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Checkbox(
                        value: isRequired,
                        onChanged: (val) {
                          setDialogState(() => isRequired = val ?? false);
                        },
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Required attribute',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF374151),
                        ),
                      ),
                    ],
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFFEF4444),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setDialogState(
                          () => error = 'Enter an attribute name.',
                        );
                        return;
                      }
                      List<String>? options;
                      if (selectedType == 'select' ||
                          selectedType == 'multiselect') {
                        final rawOpts = optionsCtrl.text.trim();
                        if (rawOpts.isEmpty) {
                          setDialogState(
                            () => error = 'Provide at least one option.',
                          );
                          return;
                        }
                        options = rawOpts
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();
                      }
                      setDialogState(() {
                        isSaving = true;
                        error = null;
                      });
                      try {
                        await _attributeProvider.createAttribute(
                          name: name,
                          dataType: selectedType,
                          appliesTo: selectedAppliesTo,
                          required: isRequired,
                          options: options ?? const [],
                        );
                        if (mounted && ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                      } catch (e) {
                        setDialogState(() {
                          isSaving = false;
                          error = e
                              .toString()
                              .replaceAll('Exception: ', '')
                              .replaceAll('StateError: ', '');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF111827),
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
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Create Attribute'),
            ),
          ],
        ),
      ),
    );
  }
}
