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

part 'catalog_manager_parts/catalog_manager_models.dart';
part 'catalog_manager_parts/catalog_manager_rows.dart';
part 'catalog_manager_parts/catalog_manager_inspector.dart';
part 'catalog_manager_parts/catalog_manager_states_and_toolbar.dart';

// ─── Data models ──────────────────────────────────────────────────────────────

enum CatalogTab { categories, collections, brands, attributes }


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
  void _updateState(VoidCallback fn) => setState(fn);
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
