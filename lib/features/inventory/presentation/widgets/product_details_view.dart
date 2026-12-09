// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../../data/product_media_repository.dart';
import '../../data/product_repository.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_image_item.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/services/product_image_resolver.dart';
import '../../data/location_repository.dart';
import 'add_product_variant_dialog.dart';
import 'stock_adjustment_view.dart';

class ProductDetailsView extends StatefulWidget {
  const ProductDetailsView({
    super.key,
    this.productId,
    this.businessId,
    this.locationId,
    this.productRepository,
    this.locationRepository,
    this.onBackToInventory,
    this.onEditProduct,
    this.onAdjustStock,
    this.onEnableTracking,
    this.initialTabIndex,
  });

  final String? productId;
  final String? businessId;
  final String? locationId;
  final ProductRepository? productRepository;
  final LocationRepository? locationRepository;
  final VoidCallback? onBackToInventory;
  final VoidCallback? onEditProduct;
  final void Function(StockAdjustmentType? type)? onAdjustStock;
  final VoidCallback? onEnableTracking;
  final int? initialTabIndex;

  @override
  State<ProductDetailsView> createState() => _ProductDetailsViewState();
}

class _ProductDetailsViewState extends State<ProductDetailsView> {
  late int _selectedTabIndex; // 0: Overview, 1: Variants, 2: Inventory, 3: Purchasing, 4: Sales, 5: Activity
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  String? _loadError;
  int _loadGeneration = 0;
  Product? _product;
  List<ProductVariant> _variants = [];
  Map<String, int> _variantBalances = {};
  int _totalStock = 0;
  List<Map<String, dynamic>> _locationBalances = [];
  String? _primaryImageUrl;
  List<ProductImageItem> _mediaList = [];
  String? _selectedGalleryColor;
  String? _categoryName;
  String? _brandName;
  String? _supplierName;

  List<String> get _distinctColors {
    return _variants
        .map((v) => v.color?.trim())
        .where((c) => c != null && c.isNotEmpty)
        .cast<String>()
        .toSet()
        .toList();
  }

  void _selectGalleryColor(String? color) {
    setState(() {
      _selectedGalleryColor = color;
      if (color == null) {
        final resolved = ProductImageResolver.resolveVariantPrimaryImage(
          images: _mediaList,
        );
        _primaryImageUrl = resolved?.remoteUrl ?? resolved?.storagePath;
      } else {
        final resolvedUrl = ProductImageResolver.resolveVariantImageUrl(
          images: _mediaList,
          colorName: color,
        );
        if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
          _primaryImageUrl = resolvedUrl;
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex ?? 0;
    CurrentBusinessService.instance.addListener(_handleContextChanged);
    AuthorizationService.instance.addListener(_handleContextChanged);
    AuthService.instance.addListener(_handleContextChanged);
    _loadProduct();
  }

  @override
  void didUpdateWidget(covariant ProductDetailsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != null &&
        widget.initialTabIndex != oldWidget.initialTabIndex) {
      _selectedTabIndex = widget.initialTabIndex!;
    }
    if (oldWidget.productId != widget.productId ||
        oldWidget.businessId != widget.businessId ||
        oldWidget.locationId != widget.locationId) {
      _loadProduct();
    }
  }

  void _handleContextChanged() => _loadProduct();

  String? _effectiveLocationId() {
    if (widget.locationId != null) return widget.locationId;
    final scope = CurrentBusinessService.instance.currentInventoryLocationId;
    return scope == 'all' || scope == 'All Locations' ? null : scope;
  }

  Future<void> _loadProduct() async {
    final requestGeneration = ++_loadGeneration;
    final requestedProductId = widget.productId;
    final requestedBusinessId =
        widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;
    final requestedLocationId = _effectiveLocationId();
    final businessGeneration =
        CurrentBusinessService.instance.locationGeneration;
    final authGeneration = AuthService.authGeneration;
    final userId = AuthService.instance.currentUser?.id;
    bool isCurrentRequest() =>
        mounted &&
        requestGeneration == _loadGeneration &&
        requestedProductId == widget.productId &&
        requestedBusinessId ==
            (widget.businessId ??
                CurrentBusinessService.instance.currentBusinessId) &&
        requestedLocationId == _effectiveLocationId() &&
        businessGeneration ==
            CurrentBusinessService.instance.locationGeneration &&
        authGeneration == AuthService.authGeneration &&
        userId == AuthService.instance.currentUser?.id;

    setState(() {
      _isLoading = true;
      _loadError = null;
      _product = null;
      _variants = [];
      _variantBalances = {};
      _totalStock = 0;
      _locationBalances = [];
      _mediaList = [];
      _primaryImageUrl = null;
      _categoryName = null;
      _brandName = null;
      _supplierName = null;
    });
    try {
      final repo = widget.productRepository ?? ProductRepository();
      String? targetId = requestedProductId;
      if (targetId == null || targetId.isEmpty) {
        final prods = await repo.getProducts(businessId: requestedBusinessId);
        if (prods.isNotEmpty) {
          targetId = prods.first.id;
        }
      }
      if (targetId != null && targetId.isNotEmpty) {
        final details = await repo.getProductDetails(
          targetId,
          businessId: requestedBusinessId,
          locationId: requestedLocationId,
        );
        if (!isCurrentRequest()) return;
        if (details != null &&
          details['product'] is Product &&
          (requestedBusinessId == null ||
            (details['product'] as Product).businessId ==
              requestedBusinessId)) {
          var mediaList = (details['media'] as List<ProductImageItem>?) ?? [];
          if (mediaList.isEmpty) {
            mediaList = ProductMediaRepository.instance.getMediaForProduct(
              targetId,
              businessId: requestedBusinessId,
            );
          }
          final resolvedPrimary =
              ProductImageResolver.resolveVariantPrimaryImage(
                images: mediaList,
              );
          final primaryImg =
              resolvedPrimary?.remoteUrl ?? resolvedPrimary?.storagePath;

          setState(() {
            _product = details['product'] as Product?;
            _variants = (details['variants'] as List<ProductVariant>?) ?? [];
            _variantBalances =
                (details['variantBalances'] as Map<String, int>?) ?? {};
            _totalStock = (details['totalStock'] as int?) ?? 0;
            _locationBalances = (details['locationBalances'] as List?)
                    ?.map((e) => Map<String, dynamic>.from(e as Map))
                    .toList() ??
                [];
            _mediaList = mediaList;
            _primaryImageUrl = primaryImg;
            _categoryName = details['categoryName'] as String?;
            _brandName = details['brandName'] as String?;
            _supplierName = details['supplierName'] as String?;
            _isLoading = false;
          });
          return;
        }
      }
    } catch (_) {
      if (!isCurrentRequest()) return;
      setState(() {
        _loadError = 'We couldn\'t load this product. Check your connection and retry.';
        _isLoading = false;
      });
      return;
    }
    if (isCurrentRequest()) {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_handleContextChanged);
    AuthorizationService.instance.removeListener(_handleContextChanged);
    AuthService.instance.removeListener(_handleContextChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48.0),
          child: CircularProgressIndicator(color: Color(0xFFD97706)),
        ),
      );
    }

    if (_product == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                size: 48,
                color: Color(0xFF94A3B8),
              ),
              const SizedBox(height: 16),
              Text(
                _loadError != null
                    ? 'Unable to load product'
                    : widget.productId != null
                    ? 'Product not found'
                    : 'No product selected',
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _loadError ?? (widget.productId != null
                    ? 'The requested product could not be found or you do not have permission to view it.'
                    : 'Select a product from inventory to inspect its details and inventory balances.'),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 20),
              if (_loadError != null) ...[
                OutlinedButton.icon(
                  key: const ValueKey('product_details_retry_button'),
                  onPressed: _loadProduct,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry'),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                onPressed: widget.onBackToInventory,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Back to Inventory'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1E1C1A),
                  side: const BorderSide(color: Color(0xFFDECDB9)),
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
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Back button
          if (widget.onBackToInventory != null) ...[
            InkWell(
              onTap: widget.onBackToInventory,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Back to Inventory',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 1. Top Product Header Card
          _buildProductHeaderCard(),
          const SizedBox(height: 20),

          // 2. Horizontal Navigation Tabs
          _buildNavigationTabs(),
          const SizedBox(height: 20),

          // 3. Tab Content
          _buildTabContent(),
          const SizedBox(height: 16),

          // 4. Bottom Legend & Real-time Info Bar
          _buildLegendBar(),
          const SizedBox(height: 36),
        ],
      ),
    );
  }

  // 1. Top Product Header Card
  Widget _buildProductHeaderCard() {
    final prod = _product!;
    final skuDisplay = prod.id.length >= 8
        ? prod.id.substring(0, 8).toUpperCase()
        : prod.id.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Product Image & Color Switcher (Requirement 13)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SafeImage(
                  source: _primaryImageUrl,
                  width: 110,
                  height: 110,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(10),
                  fallback: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF7F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFEADBCA)),
                    ),
                    child: const Icon(
                      Icons.checkroom_rounded,
                      size: 44,
                      color: Color(0xFF8D7B38),
                    ),
                  ),
                ),
              ),
              if (_distinctColors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    InkWell(
                      onTap: () => _selectGalleryColor(null),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedGalleryColor == null
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: _selectedGalleryColor == null
                                ? const Color(0xFFD97706)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Text(
                          'All',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: _selectedGalleryColor == null
                                ? const Color(0xFF92400E)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ),
                    for (final col in _distinctColors)
                      InkWell(
                        onTap: () => _selectGalleryColor(col),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _selectedGalleryColor == col
                                ? const Color(0xFFFEF3C7)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _selectedGalleryColor == col
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Text(
                            col,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: _selectedGalleryColor == col
                                  ? const Color(0xFF92400E)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(width: 22),

          // Details & KPI Cards
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title, Active Badge, and Action Buttons
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        prod.name,
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                          letterSpacing: -0.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: prod.isActive
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: prod.isActive
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF6B7280),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            prod.isActive
                                ? 'Active'
                                : (prod.isDraft ? 'Draft' : 'Archived'),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: prod.isActive
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF374151),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed:
                          AuthorizationService.instance.can('inventory.manage')
                              ? widget.onEditProduct
                              : null,
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text('Edit Product'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),

                // Subtitle
                Text(
                  'SKU: $skuDisplay   •   Brand: ${_brandName ?? 'None'}   •   Category: ${_categoryName ?? 'Uncategorized'}',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 14),

                // Summary Stat Cards
                Wrap(
                  spacing: 14,
                  runSpacing: 10,
                  children: [
                    // Card 1: Total Stock Available
                    ThreadStockTooltip.fromKey(
                      TooltipKey.availableStock,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: _totalStock > 0
                                    ? const Color(0xFFECFDF5)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                Icons.all_inbox_rounded,
                                size: 20,
                                color: _totalStock > 0
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Total Stock Available',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _totalStock > 0
                                      ? '$_totalStock units'
                                      : 'No inventory recorded',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Card 2: Supplier
                    ThreadStockTooltip.fromKey(
                      TooltipKey.supplier,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFBF4EB),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.business_outlined,
                                size: 20,
                                color: Color(0xFFB45309),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Primary Supplier',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _supplierName ?? 'None assigned',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ],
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

  // 2. Horizontal Navigation Tabs
  Widget _buildNavigationTabs() {
    final tabs = [
      {'title': 'Overview', 'icon': Icons.description_outlined},
      {
        'title': 'Variants (${_variants.length})',
        'icon': Icons.inventory_2_outlined,
      },
      {'title': 'Inventory', 'icon': Icons.storefront_outlined},
      {'title': 'Purchasing', 'icon': Icons.shopping_cart_outlined},
      {'title': 'Sales', 'icon': Icons.bar_chart_rounded},
      {'title': 'Activity', 'icon': Icons.history_rounded},
    ];

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (int i = 0; i < tabs.length; i++) ...[
              _buildTabItem(
                title: tabs[i]['title'] as String,
                icon: tabs[i]['icon'] as IconData,
                index: i,
              ),
              if (i < tabs.length - 1) const SizedBox(width: 24),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTabItem({
    required String title,
    required IconData icon,
    required int index,
  }) {
    final isActive = _selectedTabIndex == index;
    return InkWell(
      onTap: () => setState(() => _selectedTabIndex = index),
      child: Container(
        padding: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? const Color(0xFFD97706) : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isActive
                  ? const Color(0xFFB45309)
                  : const Color(0xFF6B7280),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: isActive
                    ? const Color(0xFF111827)
                    : const Color(0xFF6B7280),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 3. Tab Content
  Widget _buildTabContent() {
    if (_selectedTabIndex == 0) {
      return _buildOverviewCard();
    } else if (_selectedTabIndex == 1) {
      return _buildVariantsCard();
    } else if (_selectedTabIndex == 2) {
      return _buildInventoryCard();
    } else if (_selectedTabIndex == 3) {
      return _buildEmptyTabCard(
        'Purchasing',
        'No purchase orders recorded for this product.',
      );
    } else if (_selectedTabIndex == 4) {
      return _buildEmptyTabCard(
        'Sales',
        'No sales transactions recorded for this product.',
      );
    } else {
      return _buildEmptyTabCard(
        'Activity',
        'No activity history recorded for this product.',
      );
    }
  }

  Widget _buildOverviewCard() {
    final prod = _product!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Product Specifications',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 16),
          _buildSpecRow('Product Name', prod.name),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow('Brand', _brandName ?? 'Not Assigned'),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow('Category', _categoryName ?? 'Not Assigned'),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow('Supplier', _supplierName ?? 'Not Assigned'),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow(
            'Tax Category',
            prod.taxCategory ?? 'Standard',
            tooltip: ThreadStockTooltipRegistry.get(TooltipKey.tax),
          ),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow(
            'Track Stock Levels',
            prod.trackStockLevels ? 'Yes' : 'No',
            tooltip: const TooltipContent(
              title: 'Track Stock Levels',
              description:
                  'Enables continuous inventory tracking, quantity updates, and replenishment alerts for this item.',
              icon: Icons.inventory_2_outlined,
              accent: TooltipAccent.inventory,
            ),
          ),
          const Divider(height: 24, color: Color(0xFFF1F5F9)),
          _buildSpecRow(
            'Tags',
            prod.tags.isNotEmpty ? prod.tags.join(', ') : 'None',
          ),
        ],
      ),
    );
  }

  Widget _buildSpecRow(String label, String value, {TooltipContent? tooltip}) {
    return Row(
      children: [
        SizedBox(
          width: 180,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (tooltip != null) ...[
                const SizedBox(width: 5),
                ThreadStockTooltip(
                  title: tooltip.title,
                  description: tooltip.description,
                  icon: tooltip.icon,
                  accent: tooltip.accent,
                  child: const Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF1E293B),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVariantsCard() {
    final canManage = AuthorizationService.instance.can('inventory.manage');
    final prod = _product;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Variants (${_variants.length})',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'All configured SKU variations and inventory for this product.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                if (canManage)
                  OutlinedButton.icon(
                    onPressed: prod != null
                        ? () {
                            AddProductVariantDialog.show(
                              context,
                              productId: prod.id,
                              productName: prod.name,
                              businessId: widget.businessId ?? prod.businessId,
                              defaultCostPriceCents: _variants.isNotEmpty
                                  ? _variants.first.costPriceCents
                                  : 0,
                              defaultRetailPriceCents: _variants.isNotEmpty
                                  ? _variants.first.retailPriceCents
                                  : 0,
                              productRepository: widget.productRepository,
                              locationRepository: widget.locationRepository,
                              onVariantCreated: () {
                                _loadProduct();
                              },
                            );
                          }
                        : null,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('+ Add Variant'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      side: const BorderSide(color: Color(0xFFFDE68A)),
                      backgroundColor: const Color(0xFFFFFBEB),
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
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          if (_variants.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.style_outlined,
                      size: 36,
                      color: Color(0xFF94A3B8),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No variants yet',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'This product currently has no color or size variants configured.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            // Table Column Headers
            Container(
              color: const Color(0xFFF8FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  _variantColHeader('SKU', flex: 18),
                  _variantColHeader('Barcode', flex: 12),
                  _variantColHeader('Color', flex: 9),
                  _variantColHeader('Size', flex: 8),
                  _variantColHeader('Material', flex: 10),
                  _variantColHeader('Cost', flex: 10),
                  _variantColHeader('Selling Price', flex: 11),
                  _variantColHeader('Status', flex: 9),
                  _variantColHeader('Available Stock', flex: 13),
                  const SizedBox(width: 40),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),

            for (final v in _variants) ...[
              ThreadStockHoverRow(
                key: ValueKey('variant_row_${v.id}'),
                rowId: v.id,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    // SKU
                    Expanded(
                      flex: 18,
                      child: Text(
                        v.sku,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                    ),
                    // Barcode
                    Expanded(
                      flex: 12,
                      child: Text(
                        v.barcode?.isNotEmpty == true ? v.barcode! : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    // Color
                    Expanded(
                      flex: 9,
                      child: Text(
                        v.color?.isNotEmpty == true ? v.color! : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF374151),
                        ),
                      ),
                    ),
                    // Size
                    Expanded(
                      flex: 8,
                      child: Text(
                        v.size?.isNotEmpty == true ? v.size! : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF374151),
                        ),
                      ),
                    ),
                    // Material
                    Expanded(
                      flex: 10,
                      child: Text(
                        v.material?.isNotEmpty == true ? v.material! : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    // Cost
                    Expanded(
                      flex: 10,
                      child: Text(
                        '₹${(v.costPriceCents / 100).toStringAsFixed(2)}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    // Selling Price
                    Expanded(
                      flex: 11,
                      child: Text(
                        '₹${(v.retailPriceCents / 100).toStringAsFixed(2)}',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ),
                    // Status
                    Expanded(
                      flex: 9,
                      child: Text(
                        v.status.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: v.status.toLowerCase() == 'active'
                              ? const Color(0xFF15803D)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    // Available Stock
                    Expanded(
                      flex: 13,
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (_variantBalances[v.id] ?? 0) > 0
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFDC2626),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_variantBalances[v.id] ?? 0} units',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 3-dot action menu
                    SizedBox(
                      width: 40,
                      child: PopupMenuButton<String>(
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          size: 18,
                          color: Color(0xFF64748B),
                        ),
                        tooltip: 'Variant Actions',
                        onSelected: (action) async {
                          final canAdjust = AuthorizationService.instance.can(
                            'inventory.adjust',
                          );
                          switch (action) {
                            case 'view':
                              _showVariantDetailsDialog(v);
                              break;
                            case 'edit':
                              if (!canManage) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Permission denied: requires inventory.manage',
                                    ),
                                    backgroundColor: Color(0xFFDC2626),
                                  ),
                                );
                                return;
                              }
                              unawaited(AddProductVariantDialog.show(
                                context,
                                productId: prod?.id ?? v.productId,
                                productName: prod?.name ?? 'Product',
                                businessId:
                                    widget.businessId ?? prod?.businessId,
                                initialVariant: v,
                                currentStock: _variantBalances[v.id] ?? 0,
                                productRepository: widget.productRepository,
                                locationRepository: widget.locationRepository,
                                onVariantCreated: () {
                                  _loadProduct();
                                },
                              ));
                              break;
                            case 'adjust_stock':
                              if (!canAdjust) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Permission denied: requires inventory.adjust',
                                    ),
                                    backgroundColor: Color(0xFFDC2626),
                                  ),
                                );
                                return;
                              }
                              _handleAdjustStock(StockAdjustmentType.correct);
                              break;
                            case 'stock_history':
                              setState(() => _selectedTabIndex = 2);
                              break;
                            case 'toggle_status':
                              if (!canManage) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Permission denied: requires inventory.manage',
                                    ),
                                    backgroundColor: Color(0xFFDC2626),
                                  ),
                                );
                                return;
                              }
                              final shouldDisable =
                                  v.status != 'inactive' &&
                                  v.status != 'disabled';
                              try {
                                final repo =
                                    widget.productRepository ??
                                    ProductRepository();
                                await repo.disableVariant(
                                  v.id,
                                  disable: shouldDisable,
                                );
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        shouldDisable
                                            ? 'Variant disabled'
                                            : 'Variant enabled',
                                      ),
                                      backgroundColor: const Color(0xFF1E1B18),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  unawaited(_loadProduct());
                                }
                              } catch (e) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Error: $e'),
                                      backgroundColor: const Color(0xFFDC2626),
                                    ),
                                  );
                                }
                              }
                              break;
                          }
                        },
                        itemBuilder: (context) {
                          final canAdjust = AuthorizationService.instance.can(
                            'inventory.adjust',
                          );
                          return [
                            const PopupMenuItem(
                              value: 'view',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.visibility_outlined,
                                    size: 16,
                                    color: Color(0xFF475569),
                                  ),
                                  SizedBox(width: 8),
                                  Text('View', style: TextStyle(fontSize: 13)),
                                ],
                              ),
                            ),
                            if (canManage)
                              const PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                      color: Color(0xFF475569),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Edit Variant',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            if (canAdjust)
                              const PopupMenuItem(
                                value: 'adjust_stock',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 16,
                                      color: Color(0xFF475569),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Adjust Stock',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            const PopupMenuItem(
                              value: 'stock_history',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.history_rounded,
                                    size: 16,
                                    color: Color(0xFF475569),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Stock History',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            if (canManage)
                              PopupMenuItem(
                                value: 'toggle_status',
                                child: Row(
                                  children: [
                                    Icon(
                                      (v.status == 'inactive' ||
                                              v.status == 'disabled')
                                          ? Icons.check_circle_outline
                                          : Icons.block_rounded,
                                      size: 16,
                                      color: (v.status == 'inactive' ||
                                              v.status == 'disabled')
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFFDC2626),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      (v.status == 'inactive' ||
                                              v.status == 'disabled')
                                          ? 'Enable Variant'
                                          : 'Disable Variant',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: (v.status == 'inactive' ||
                                                v.status == 'disabled')
                                            ? const Color(0xFF16A34A)
                                            : const Color(0xFFDC2626),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ];
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],
          ],
        ],
      ),
    );
  }

  void _showVariantDetailsDialog(ProductVariant v) {
    final stock = _variantBalances[v.id] ?? 0;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                      'Variant Specifications',
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: const Color(0xFF94A3B8),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final variantImg =
                        ProductImageResolver.resolveVariantImageUrl(
                          images: _mediaList,
                          colorOptionValueId: v.colorOptionValueId,
                          colorName: v.color,
                        );
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SafeImage(
                            source: variantImg ?? _primaryImageUrl,
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                            fallback: Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAF7F2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFEADBCA),
                                ),
                              ),
                              child: const Icon(
                                Icons.checkroom_rounded,
                                size: 32,
                                color: Color(0xFF8D7B38),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                _buildSpecRow('SKU', v.sku),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Barcode',
                  v.barcode?.isNotEmpty == true ? v.barcode! : '—',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Color',
                  v.color?.isNotEmpty == true ? v.color! : '—',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Size',
                  v.size?.isNotEmpty == true ? v.size! : '—',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Material',
                  v.material?.isNotEmpty == true ? v.material! : '—',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Unit Cost',
                  '₹${(v.costPriceCents / 100).toStringAsFixed(2)}',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow(
                  'Selling Price',
                  '₹${(v.retailPriceCents / 100).toStringAsFixed(2)}',
                ),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow('Status', v.status.toUpperCase()),
                const Divider(height: 20, color: Color(0xFFF1F5F9)),
                _buildSpecRow('Available Stock', '$stock units'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _variantColHeader(String title, {required int flex}) {
    Widget text = Text(
      title,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF64748B),
        letterSpacing: 0.2,
      ),
    );

    if (title == 'SKU') {
      text = ThreadStockTooltip(
        title: 'SKU (Stock Keeping Unit)',
        description:
            'Unique alphanumeric identifier assigned to this distinct product variant.',
        icon: Icons.qr_code_rounded,
        accent: TooltipAccent.inventory,
        child: text,
      );
    } else if (title == 'Barcode') {
      text = ThreadStockTooltip(
        title: 'Barcode / UPC',
        description:
            'Scannable barcode used for point-of-sale scanning and receiving.',
        icon: Icons.barcode_reader,
        accent: TooltipAccent.inventory,
        child: text,
      );
    } else if (title == 'Status') {
      text = ThreadStockTooltip.fromKey(TooltipKey.status, child: text);
    } else if (title == 'Available Stock') {
      text = ThreadStockTooltip.fromKey(TooltipKey.availableStock, child: text);
    }

    return Expanded(flex: flex, child: text);
  }

  void _handleAdjustStock(StockAdjustmentType? type) {
    if (widget.onAdjustStock != null) {
      widget.onAdjustStock!(type);
    } else {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 40,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 750),
            child: StockAdjustmentView(
              initialProductId: _product?.id,
              initialAdjustmentType: type,
              onAdjustStockCompleted: () {
                Navigator.of(ctx).pop();
                _loadProduct();
              },
            ),
          ),
        ),
      );
    }
  }

  Future<void> _handleEnableTracking() async {
    if (_product == null) return;
    if (widget.onEnableTracking != null) {
      widget.onEnableTracking!();
      return;
    }
    try {
      final updated = _product!.copyWith(trackStockLevels: true);
      final repo = widget.productRepository ?? ProductRepository();
      await repo.updateProduct(updated);
      if (mounted) {
        setState(() {
          _product = updated;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Stock tracking enabled for this product.'),
            backgroundColor: Color(0xFF15803D),
          ),
        );
      }
    } on OptimisticLockException catch (ole) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ole.message),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Refresh',
              textColor: Colors.white,
              onPressed: _loadProduct,
            ),
          ),
        );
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

  Widget _buildInventoryCard() {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    final trackStock = _product?.trackStockLevels ?? false;

    // State 1: Tracking Disabled
    if (!trackStock) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.sensors_off_outlined,
                  size: 28,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Tracking Disabled',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Stock tracking is currently disabled for this product.\nEnable tracking to monitor available, committed, and damaged inventory across locations.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF64748B),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _handleEnableTracking,
                icon: const Icon(Icons.tune, size: 16),
                label: const Text('Enable Tracking'),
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
                ),
              ),
            ],
          ),
        ),
      );
    }

    // State 2: Tracking enabled but zero stock / no balance recorded
    if (_totalStock == 0 && _locationBalances.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 28,
                  color: Color(0xFFD97706),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'No stock recorded',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'No stock balances recorded for this product across active locations.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF64748B),
                ),
              ),
              if (canAdjust) ...[
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => _handleAdjustStock(StockAdjustmentType.add),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Stock'),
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
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // State 3: Stock Balances Table
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stock Balances',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Total Available: $_totalStock units',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              if (canAdjust)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () =>
                          _handleAdjustStock(StockAdjustmentType.add),
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('Add Stock'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF15803D),
                        side: const BorderSide(color: Color(0xFF86EFAC)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () => _handleAdjustStock(null),
                      icon: const Icon(Icons.tune, size: 15),
                      label: const Text('Adjust Stock'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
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
            ],
          ),
          const SizedBox(height: 20),
          // Location Table Header: Location | Available | Committed | Damaged | Last Counted
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'Location',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Available',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Committed',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Damaged',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Last Counted',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Location Table Rows
          if (_locationBalances.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Text(
                'No location breakdown available.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF94A3B8),
                ),
              ),
            )
          else
            for (int idx = 0; idx < _locationBalances.length; idx++) ...[
              () {
                final loc = _locationBalances[idx];
                final locName =
                    loc['locationName'] as String? ?? 'Stock Location';
                final avail = loc['availableQty'] as int? ?? 0;
                final committed = loc['committedQty'] as int? ?? 0;
                final damaged = loc['damagedQty'] as int? ?? 0;
                final lastCountedRaw = loc['lastCountedAt'] as String?;
                String lastCountedStr = 'Never';
                if (lastCountedRaw != null && lastCountedRaw.isNotEmpty) {
                  final parsed = DateTime.tryParse(lastCountedRaw);
                  if (parsed != null) {
                    lastCountedStr =
                        '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
                  } else {
                    lastCountedStr = lastCountedRaw;
                  }
                }
                return ThreadStockHoverRow(
                  key: ValueKey('loc_row_${locName}_$idx'),
                  rowId: 'loc_${locName}_$idx',
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: const Border(
                  bottom: BorderSide(color: Color(0xFFF1F5F9)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        locName,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '$avail units',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '$committed units',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '$damaged units',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: damaged > 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        lastCountedStr,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }(),
            ],
        ],
      ),
    );
  }

  Widget _buildEmptyTabCard(String title, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inbox_outlined,
              size: 36,
              color: Color(0xFF94A3B8),
            ),
            const SizedBox(height: 12),
            Text(
              'No $title records',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 4. Bottom Legend & Real-time Info Bar
  Widget _buildLegendBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildLegendItem(const Color(0xFF10B981), 'Healthy stock'),
              const SizedBox(width: 16),
              _buildLegendItem(const Color(0xFFF59E0B), 'Low stock'),
              const SizedBox(width: 16),
              _buildLegendItem(const Color(0xFFEF4444), 'Out of stock'),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: Color(0xFF64748B),
              ),
              const SizedBox(width: 6),
              Text(
                'Stock levels are updated in real-time.',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color dotColor, String label) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            color: const Color(0xFF4B5563),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
