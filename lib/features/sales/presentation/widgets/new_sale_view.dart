// ignore_for_file: deprecated_member_use, unused_field
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/config/app_preferences_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/money/money_minor.dart';
import '../../../../core/storage/signed_media_url_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/utils/money_parser.dart';
import '../../../../core/widgets/dialog_controller_scope.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../../../inventory/data/inventory_repository.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/product_media_repository.dart';
import '../../../inventory/data/product_repository.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../../inventory/domain/models/product_inventory_summary.dart';
import '../../../catalog/data/catalog_search_repository.dart';
import '../../../catalog/domain/models/catalog_search_query.dart';
import '../../../catalog/domain/models/catalog_search_result.dart';
import '../../../inventory/data/brand_repository.dart';
import '../../../inventory/data/category_repository.dart';
import '../../../inventory/data/collection_repository.dart';
import '../../../inventory/domain/models/product_variant.dart';
import '../../../inventory/domain/services/product_image_resolver.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../data/pending_sale_operation_store.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/sale.dart';
import '../../domain/models/sale_quote.dart';
import '../../domain/services/customer_input_classifier.dart';
import '../active_sale_session.dart';
import 'sale_complete_modal.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'new_sale/new_sale_models.dart';
part 'new_sale/new_sale_widgets.dart';
part 'new_sale/new_sale_customer_dialog.dart';
part 'new_sale/new_sale_checkout.dart';
part 'new_sale/new_sale_modifiers.dart';
part 'new_sale/new_sale_catalog.dart';
part 'new_sale/new_sale_cart_panel.dart';

enum QuoteState { loading, valid, stale, error }


class NewSaleView extends StatefulWidget {
  const NewSaleView({
    super.key,
    this.onBackToOverview,
    this.salesRepository,
    this.onConfigureGst,
    this.initialLocationId,
    this.initialLocations,
    this.initialBusinessId,
  });

  final VoidCallback? onBackToOverview;
  final SalesRepository? salesRepository;
  final VoidCallback? onConfigureGst;
  final String? initialLocationId;
  final List<StockLocation>? initialLocations;
  final String? initialBusinessId;

  @override
  State<NewSaleView> createState() => _NewSaleViewState();
}

class _NewSaleViewState extends State<NewSaleView> {
  void _updateState(VoidCallback fn) => setState(fn);
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final CatalogSearchRepository _catalogSearchRepo = CatalogSearchRepository();
  CatalogSearchResult<PosProduct>? _searchResult;
  Timer? _searchDebounceTimer;
  int _searchSequence = 0;
  bool _isSearching = false;
  int _keyboardSelectedIndex = -1;

  List<String> _availableCategories = const ['All'];
  List<String> _availableCollections = const ['All'];
  List<String> _availableColors = const ['All'];
  List<String> _availableSizes = const ['All'];

  SalesRepository get _salesRepository =>
      widget.salesRepository ?? SalesRepository.instance;

  String _selectedCategory = 'All';
  String _selectedCollection = 'All';
  String _selectedColor = 'All';
  String _selectedSize = 'All';
  String _selectedSort = 'Popular';
  bool _isGridView = false;

  String? _selectedCustomer;
  String? _selectedCustomerId;
  String? _customerPhone; // E.164 phone of attached customer
  String? _resumedSaleId;
  String? _locationId;
  String? _lastKnownBusinessId;
  List<StockLocation> _businessLocations = [];
  bool _isProcessingSale = false;
  bool _isHoldingSale = false;
  bool _skipSessionPersist = false;
  SalesDiscountType _discountType = SalesDiscountType.percentage;
  double _discountInputValue = 0.0;
  String? _saleNote;
  CartPaymentState _paymentState = const CartPaymentState();

  List<PosProduct> _catalog = [];
  Map<String, ProductInventorySummary> _summariesMap = {};
  bool _isLoadingProducts = true;
  String? _productsError;

  SaleCatalogState _catalogState = SaleCatalogState.initializing;
  SaleLocationState _locationState = SaleLocationState.loading;

  List<PosCartItem> _cartItems = [];

  // Server-authoritative quote state
  SaleQuote? _currentQuote;
  QuoteState _quoteState = QuoteState.valid;
  String? _quoteErrorMessage;
  Timer? _quoteDebounceTimer;
  int _quoteRevision = 0;


  List<StockLocation> _saleLocations(
    String? businessId,
    List<StockLocation> locations,
  ) => locations
      .where(
        (location) =>
            location.businessId == businessId &&
            location.status == 'active' &&
            _canUseSaleLocation(location.id, businessId),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    _lastKnownBusinessId = widget.initialBusinessId ??
        CurrentBusinessService.instance.currentBusinessId;
    _bootstrapInitialLocationAndState();
    _restoreActiveSession();
    _triggerTaxQuote(immediate: true);
    ActiveSaleSession.instance.addListener(_onActiveSessionChanged);
    CurrentBusinessService.instance.addListener(_onBusinessOrLocationChanged);
    InventoryChangeNotifier.instance.addListener(_onInventoryOrLocationChanged);
    _searchController.addListener(() {
      setState(() {});
    });
    _loadProducts();
  }


  @override
  void dispose() {
    _quoteDebounceTimer?.cancel();
    _quoteDebounceTimer = null;
    ActiveSaleSession.instance.removeListener(_onActiveSessionChanged);
    CurrentBusinessService.instance.removeListener(
      _onBusinessOrLocationChanged,
    );
    InventoryChangeNotifier.instance.removeListener(
      _onInventoryOrLocationChanged,
    );
    _persistActiveSession(triggerQuote: false);
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }


  SalesDiscountType lineDiscountType(String value) {
    return value == 'flat'
        ? SalesDiscountType.flat
        : SalesDiscountType.percentage;
  }


  int get _totalAmountMinor =>
      _currentQuote?.totalMinor ?? (_totalAmount * 100).round();

  bool get _hasValidQuote =>
      _quoteState == QuoteState.valid && _currentQuote != null;


  List<PosCartItem> get _stockShortages => _cartItems
      .where(
        (item) =>
            !item.product.isCustom && item.quantity > item.product.stockCount,
      )
      .toList();


  @visibleForTesting
  void applyDiscountForTesting({
    required SalesDiscountType type,
    required double inputValue,
  }) {
    _mutateCart(() {
      _discountType = type;
      _discountInputValue = inputValue;
    });
  }

  @visibleForTesting
  void removeDiscountForTesting() {
    _mutateCart(() {
      _discountInputValue = 0.0;
    });
  }

  @visibleForTesting
  void setCartItemsForTesting(List<PosCartItem> items) {
    _mutateCart(() {
      _cartItems = List.from(items);
    });
  }

  @visibleForTesting
  double get subtotalForTesting => _subtotal;

  @visibleForTesting
  double get calculatedDiscountAmountForTesting => _calculatedDiscountAmount;

  @visibleForTesting
  double get taxableSubtotalForTesting => _taxableSubtotal;

  @visibleForTesting
  double get taxAmountForTesting => _taxAmount;

  @visibleForTesting
  double get totalAmountForTesting => _totalAmount;

  @visibleForTesting
  SalesDiscountType get discountTypeForTesting => _discountType;

  @visibleForTesting
  double get discountInputValueForTesting => _discountInputValue;

  @visibleForTesting
  bool get isProcessingSaleForTesting => _isProcessingSale;

  @visibleForTesting
  QuoteState get quoteStateForTesting => _quoteState;

  @visibleForTesting
  SaleQuote? get currentQuoteForTesting => _currentQuote;

  @visibleForTesting
  Future<void> executeTaxQuoteForTesting() => _executeTaxQuote();

  @visibleForTesting
  Future<CompleteSaleResult> completeSaleForTesting({
    String paymentMethod = 'cash',
  }) async {
    if (!_hasValidQuote) {
      return const CompleteSaleResult(
        success: false,
        errorMessage: 'A valid tax quote is required.',
      );
    }
    final quote = _currentQuote!;
    final businessId =
        CurrentBusinessService.instance.currentBusinessId ?? 'default_business';
    final itemsPayload = quote.lines.map((line) => line.toJson()).toList();

    return await _salesRepository.completeSale(
      businessId: businessId,
      locationId: _locationId,
      customerId: _selectedCustomerId,
      customerName: _selectedCustomer,
      subtotal: quote.subtotal,
      discount: quote.discount,
      discountType: _discountType == SalesDiscountType.percentage
          ? 'percentage'
          : 'flat',
      discountRate: _discountInputValue,
      tax: quote.tax,
      total: quote.total,
      currencyCode: quote.currencyCode,
      idempotencyKey: 'test_${DateTime.now().millisecondsSinceEpoch}',
      items: itemsPayload,
      payments: [
        {
          'payment_method': paymentMethod,
          'amount_minor': _totalAmountMinor,
          'processing_type': 'recorded',
          'currency_code': _currentQuote!.currencyCode,
        },
      ],
    );
  }


  Future<void> _showVariantSelectionModal(
    PosProduct product,
    List<ProductVariant> variants, {
    ProductVariant? prioritizedVariant,
    String? searchQuery,
  }) async {
    final inventoryRepo = InventoryRepository();
    final variantStockMap = <String, int>{};
    for (final v in variants) {
      final balances = await inventoryRepo.getVariantBalances(
        variantId: v.id,
        locationId: _locationId,
        businessId: CurrentBusinessService.instance.currentBusiness?.id,
      );
      variantStockMap[v.id] = balances['available'] ?? 0;
    }

    if (!mounted) return;

    final sortedVariants = List<ProductVariant>.from(variants);
    final q = (searchQuery ?? '').trim().toLowerCase();
    sortedVariants.sort((a, b) {
      if (prioritizedVariant != null) {
        if (a.id == prioritizedVariant.id) return -1;
        if (b.id == prioritizedVariant.id) return 1;
      }
      if (q.isNotEmpty) {
        final aMatch =
            a.sku.toLowerCase().contains(q) ||
            (a.color ?? '').toLowerCase().contains(q) ||
            (a.size ?? '').toLowerCase().contains(q) ||
            (a.barcode ?? '').toLowerCase().contains(q);
        final bMatch =
            b.sku.toLowerCase().contains(q) ||
            (b.color ?? '').toLowerCase().contains(q) ||
            (b.size ?? '').toLowerCase().contains(q) ||
            (b.barcode ?? '').toLowerCase().contains(q);
        if (aMatch && !bMatch) return -1;
        if (!aMatch && bMatch) return 1;
      }
      return 0;
    });

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 580,
                  maxHeight: 600,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Select Variant',
                                  style: GoogleFonts.inter(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${product.title} • Choose specific option to add',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    color: const Color(0xFF756D62),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              color: Color(0xFF756D62),
                            ),
                            onPressed: () => Navigator.of(dialogCtx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: Color(0xFFE9E0D3)),
                      const SizedBox(height: 16),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: sortedVariants.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final v = sortedVariants[idx];
                            final stock = variantStockMap[v.id] ?? 0;
                            final price = v.retailPriceCents > 0
                                ? (v.retailPriceCents / 100).round()
                                : (v.costPriceCents / 100).round();
                            final isOutOfStock = stock <= 0;
                            final attrs = [
                              if (v.color != null && v.color!.isNotEmpty)
                                v.color!,
                              if (v.size != null && v.size!.isNotEmpty) v.size!,
                              if (v.material != null && v.material!.isNotEmpty)
                                v.material!,
                            ].join(' / ');

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isOutOfStock
                                    ? const Color(0xFFF9F9F8)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isOutOfStock
                                      ? const Color(0xFFE9E0D3)
                                      : const Color(0xFFD6D0C7),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Builder(
                                    builder: (context) {
                                      final productMedia =
                                          ProductMediaRepository.instance
                                              .getMediaForProduct(product.id);
                                      final variantImg =
                                          ProductImageResolver.resolveVariantImageUrl(
                                            images: productMedia,
                                            colorOptionValueId:
                                                v.colorOptionValueId,
                                            colorName: v.color,
                                          );
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          right: 12,
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          child: SafeImage(
                                            source:
                                                (variantImg != null &&
                                                    variantImg.isNotEmpty)
                                                ? variantImg
                                                : product.imageAsset,
                                            width: 38,
                                            height: 38,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              attrs.isNotEmpty
                                                  ? attrs
                                                  : 'Default Variant',
                                              style: GoogleFonts.inter(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: const Color(0xFF1E1C1A),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isOutOfStock
                                                    ? const Color(0xFFFEE2E2)
                                                    : const Color(0xFFECFDF5),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                isOutOfStock
                                                    ? 'Out of stock'
                                                    : '$stock in stock',
                                                style: GoogleFonts.inter(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: isOutOfStock
                                                      ? const Color(0xFFDC2626)
                                                      : const Color(0xFF059669),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'SKU: ${v.sku}${v.barcode != null && v.barcode!.isNotEmpty ? ' • Barcode: ${v.barcode}' : ''}',
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            color: const Color(0xFF756D62),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '₹${_formatCurrency(price)}',
                                    style: GoogleFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  ElevatedButton(
                                    onPressed: isOutOfStock
                                        ? null
                                        : () {
                                            Navigator.of(dialogCtx).pop();
                                            final variantTag = [
                                              if (v.color != null &&
                                                  v.color!.isNotEmpty)
                                                v.color!,
                                              if (v.size != null &&
                                                  v.size!.isNotEmpty)
                                                v.size!,
                                              if (v.material != null &&
                                                  v.material!.isNotEmpty)
                                                v.material!,
                                            ].join(' • ');

                                            final subtitle =
                                                variantTag.isNotEmpty
                                                ? '$variantTag • SKU: ${v.sku}'
                                                : 'SKU: ${v.sku}';

                                            final productMedia =
                                                ProductMediaRepository.instance
                                                    .getMediaForProduct(
                                                      product.id,
                                                    );
                                            final variantImgUrl =
                                                ProductImageResolver.resolveVariantImageUrl(
                                                  images: productMedia,
                                                  colorOptionValueId:
                                                      v.colorOptionValueId,
                                                  colorName: v.color,
                                                );

                                            final variantProduct = PosProduct(
                                              id: product.id,
                                              title: product.title,
                                              variantSubtitle: subtitle,
                                              imageAsset:
                                                  (variantImgUrl != null &&
                                                      variantImgUrl.isNotEmpty)
                                                  ? variantImgUrl
                                                  : product.imageAsset,
                                              price: price,
                                              stockCount: stock,
                                              normalTags: product.normalTags,
                                              highlightTag: stock > 0
                                                  ? 'In Stock'
                                                  : 'Out of Stock',
                                              variantId: v.id,
                                              sku: v.sku,
                                              costPrice: v.costPriceCents > 0
                                                  ? (v.costPriceCents / 100)
                                                        .round()
                                                  : 0,
                                              taxCategory: product.taxCategory,
                                            );
                                            _addToCart(variantProduct);
                                          },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF1E1C1A),
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: const Color(
                                        0xFFE9E0D3,
                                      ),
                                      disabledForegroundColor: const Color(
                                        0xFF8A8275,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    child: Text(
                                      'Add',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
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
    return Focus(
      autofocus: false,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;

        final isControlOrMeta =
            HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed;

        // Ctrl+K / Cmd+K: Focus search field
        if (isControlOrMeta && event.logicalKey == LogicalKeyboardKey.keyK) {
          _focusSearchField();
          return KeyEventResult.handled;
        }

        // Escape: clear search or reset keyboard selection
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _handleEscapeKey();
          return KeyEventResult.handled;
        }

        // Arrow down: navigate displayed search results
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _handleArrowDown();
          return KeyEventResult.handled;
        }

        // Arrow up: navigate displayed search results
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _handleArrowUp();
          return KeyEventResult.handled;
        }

        // Enter: add selected item to cart (if not actively typing in an input other than search)
        if (event.logicalKey == LogicalKeyboardKey.enter &&
            !_searchFocusNode.hasFocus) {
          if (_keyboardSelectedIndex >= 0 &&
              _keyboardSelectedIndex < _displayedMatches.length) {
            final match = _displayedMatches[_keyboardSelectedIndex];
            _handleProductAdd(match.item, matchedVariant: match.matchedVariant);
            return KeyEventResult.handled;
          }
        }

        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 20,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 1050;

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Section: Catalog, Search & Quick Actions (isolated repaint layer)
                    Expanded(
                      child: RepaintBoundary(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildCatalogHeader(),
                              if (_locationState == SaleLocationState.none &&
                                  !_isLoadingProducts) ...[
                                const SizedBox(height: 12),
                                _buildNoLocationBanner(),
                              ],
                              const SizedBox(height: 16),
                              _buildSearchAndBarcodeBar(),
                              const SizedBox(height: 14),
                              _buildFilterToolbar(),
                              const SizedBox(height: 16),
                              RepaintBoundary(child: _buildProductList()),
                              const SizedBox(height: 24),
                              _buildQuickActionsSection(),
                              const SizedBox(height: 32),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),

                    // Right Section: Active Cart Card (fixed width 380-420px, isolated repaint layer)
                    SizedBox(
                      width: 390,
                      child: RepaintBoundary(child: _buildActiveCartCard()),
                    ),
                  ],
                );
              }

              // Stacked Layout for compact window
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildCatalogHeader(),
                    if (_locationState == SaleLocationState.none &&
                        !_isLoadingProducts) ...[
                      const SizedBox(height: 12),
                      _buildNoLocationBanner(),
                    ],
                    const SizedBox(height: 16),
                    _buildSearchAndBarcodeBar(),
                    const SizedBox(height: 14),
                    _buildFilterToolbar(),
                    const SizedBox(height: 16),
                    _buildProductList(),
                    const SizedBox(height: 24),
                    _buildActiveCartCard(),
                    const SizedBox(height: 24),
                    _buildQuickActionsSection(),
                    const SizedBox(height: 32),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }


  Widget _buildProductListCard(
    CatalogSearchMatchItem<PosProduct> match, {
    bool isSelected = false,
  }) {
    final product = match.item;
    final matchedVariant = match.matchedVariant;

    return Container(
      decoration: BoxDecoration(
        color: isSelected
            ? const Color(0xFFFCFAF7)
            : Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected ? const Color(0xFFBA8A55) : const Color(0xFFE9E0D3),
          width: isSelected ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF2A231A,
            ).withOpacity(isSelected ? 0.06 : 0.02),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          // Product Image Thumbnail (72x72)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 68,
              height: 68,
              color: const Color(0xFFF7F4EF),
              child: SafeImage(
                source: product.imageAsset,
                width: 68,
                height: 68,
                fit: BoxFit.cover,
                borderRadius: BorderRadius.circular(8),
                fallback: const Center(
                  child: Icon(
                    Icons.inventory_2_outlined,
                    color: Color(0xFF8A8275),
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),

          // Title, Subtitle, Tags
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  product.title,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  product.variantSubtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF756D62),
                  ),
                ),
                if (matchedVariant != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3EBE1),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE5D7C5)),
                        ),
                        child: Text(
                          'Matched: ${[if (matchedVariant.color != null && matchedVariant.color!.isNotEmpty) matchedVariant.color!, if (matchedVariant.size != null && matchedVariant.size!.isNotEmpty) matchedVariant.size!, matchedVariant.sku].join(' / ')}',
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF8C6839),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),

                // Tags Row
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ...product.normalTags.map(
                      (tag) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5EFE9),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE5DDD0)),
                        ),
                        child: Text(
                          tag,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF5A5247),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDF5E6),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFF0DEC0)),
                      ),
                      child: Text(
                        product.highlightTag,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF94672D),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),

          // Stock count (green if available, red/grey if out of stock)
          Text(
            product.stockCount <= 0
                ? 'Out of stock'
                : '${product.stockCount} available',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: product.stockCount <= 0
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF1E7E34),
            ),
          ),
          const SizedBox(width: 24),

          // Price
          Text(
            '₹${_formatCurrency(product.price)}',
            style: GoogleFonts.inter(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(width: 20),

          // Add Button
          Builder(
            builder: (context) {
              final summary = _summariesMap[product.id];
              final hasMultiVariants = (summary?.variants.length ?? 0) > 1;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: product.stockCount <= 0 || _locationId == null
                      ? null
                      : () => _handleProductAdd(
                          product,
                          matchedVariant: matchedVariant,
                        ),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: product.stockCount <= 0 || _locationId == null
                          ? const Color(0xFFD6D0C7)
                          : const Color(0xFF1E1C1A),
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: product.stockCount <= 0 || _locationId == null
                          ? null
                          : [
                              BoxShadow(
                                color: const Color(
                                  0xFF1E1C1A,
                                ).withOpacity(0.12),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                    ),
                    child: Text(
                      product.stockCount <= 0
                          ? 'Out of stock'
                          : (hasMultiVariants ? 'Select Variant' : 'Add'),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: product.stockCount <= 0 || _locationId == null
                            ? const Color(0xFF756D62)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProductGridCard(
    CatalogSearchMatchItem<PosProduct> match, {
    bool isSelected = false,
  }) {
    final product = match.item;
    final matchedVariant = match.matchedVariant;

    return Container(
      decoration: BoxDecoration(
        color: isSelected
            ? const Color(0xFFFCFAF7)
            : Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected ? const Color(0xFFBA8A55) : const Color(0xFFE9E0D3),
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: double.infinity,
                color: const Color(0xFFF7F4EF),
                child: SafeImage(
                  source: product.imageAsset,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(6),
                  fallback: const Center(
                    child: Icon(
                      Icons.inventory_2_outlined,
                      color: Color(0xFF8A8275),
                      size: 32,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            product.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            product.stockCount <= 0
                ? 'Out of stock'
                : '${product.stockCount} available',
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: product.stockCount <= 0
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF1E7E34),
              fontWeight: FontWeight.w500,
            ),
          ),
          if (matchedVariant != null) ...[
            const SizedBox(height: 2),
            Text(
              'Matched: ${matchedVariant.sku}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10,
                color: const Color(0xFF8C6839),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '₹${_formatCurrency(product.price)}',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Builder(
                builder: (context) {
                  final summary = _summariesMap[product.id];
                  final hasMultiVariants = (summary?.variants.length ?? 0) > 1;
                  return InkWell(
                    onTap: product.stockCount <= 0 || _locationId == null
                        ? null
                        : () => _handleProductAdd(
                            product,
                            matchedVariant: matchedVariant,
                          ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: product.stockCount <= 0 || _locationId == null
                            ? const Color(0xFFD6D0C7)
                            : const Color(0xFF1E1C1A),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        product.stockCount <= 0
                            ? 'Out of stock'
                            : (hasMultiVariants ? 'Choose' : 'Add'),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: product.stockCount <= 0 || _locationId == null
                              ? const Color(0xFF756D62)
                              : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }


  Widget _buildReceiptRow(
    String label,
    String value, {
    Color? color,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: isBold ? 14 : 12.5,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
            color: isBold ? const Color(0xFF181513) : const Color(0xFF6B6358),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: isBold ? 16 : 13,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            color:
                color ??
                (isBold ? const Color(0xFF181513) : const Color(0xFF2E2720)),
          ),
        ),
      ],
    );
  }


  @visibleForTesting
  void addCustomItemForTesting({
    required String name,
    required int priceMinor,
    int quantity = 1,
  }) {
    _addCustomItemInternal(
      name: name,
      priceMinor: priceMinor,
      quantity: quantity,
    );
  }


}


