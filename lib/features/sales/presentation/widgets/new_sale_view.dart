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
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/utils/money_parser.dart';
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

enum QuoteState { loading, valid, stale, error }

class PosProduct implements CatalogSearchableItem {
  @override
  final String id;
  @override
  final String title;
  final String variantSubtitle;
  final String imageAsset;
  @override
  final int price;
  @override
  final int stockCount;
  final List<String> normalTags;
  final String highlightTag;
  final String? variantId;
  @override
  final String? sku;
  final int? costPrice;
  final String? taxCategory;
  final String? brandId;
  @override
  final String? brandName;
  final String? categoryId;
  @override
  final String? categoryName;
  final String? collectionId;
  @override
  final String? collectionName;
  @override
  final List<ProductVariant> variants;
  final int? priceMinor;
  final bool isCustom;

  const PosProduct({
    required this.id,
    required this.title,
    required this.variantSubtitle,
    required this.imageAsset,
    required this.price,
    required this.stockCount,
    required this.normalTags,
    required this.highlightTag,
    this.variantId,
    this.sku,
    this.costPrice,
    this.taxCategory,
    this.brandId,
    this.brandName,
    this.categoryId,
    this.categoryName,
    this.collectionId,
    this.collectionName,
    this.variants = const [],
    this.priceMinor,
    this.isCustom = false,
  });

  int get effectivePriceMinor => priceMinor ?? (price * 100);

  @override
  List<String> get tags => normalTags;

  @override
  bool get isActive => true;

  PosProduct copyWith({
    String? id,
    String? title,
    String? variantSubtitle,
    String? imageAsset,
    int? price,
    int? stockCount,
    List<String>? normalTags,
    String? highlightTag,
    String? variantId,
    String? sku,
    int? costPrice,
    String? taxCategory,
    String? brandId,
    String? brandName,
    String? categoryId,
    String? categoryName,
    String? collectionId,
    String? collectionName,
    List<ProductVariant>? variants,
    int? priceMinor,
    bool? isCustom,
  }) {
    return PosProduct(
      id: id ?? this.id,
      title: title ?? this.title,
      variantSubtitle: variantSubtitle ?? this.variantSubtitle,
      imageAsset: imageAsset ?? this.imageAsset,
      price: price ?? this.price,
      stockCount: stockCount ?? this.stockCount,
      normalTags: normalTags ?? this.normalTags,
      highlightTag: highlightTag ?? this.highlightTag,
      variantId: variantId ?? this.variantId,
      sku: sku ?? this.sku,
      costPrice: costPrice ?? this.costPrice,
      taxCategory: taxCategory ?? this.taxCategory,
      brandId: brandId ?? this.brandId,
      brandName: brandName ?? this.brandName,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      collectionId: collectionId ?? this.collectionId,
      collectionName: collectionName ?? this.collectionName,
      variants: variants ?? this.variants,
      priceMinor: priceMinor ?? this.priceMinor,
      isCustom: isCustom ?? this.isCustom,
    );
  }
}

enum SalesDiscountType { percentage, flat }

class SalesDiscountCalculator {
  /// Calculates the discount in rupees using safe minor currency units (paise).
  static double calculateDiscountAmount({
    required double subtotal,
    required SalesDiscountType type,
    required double inputValue,
  }) {
    if (inputValue <= 0 || subtotal <= 0) return 0.0;
    final subtotalPaise = (subtotal * 100).round();
    if (type == SalesDiscountType.percentage) {
      final paise = ((subtotalPaise * inputValue) / 100).round();
      final calculated = paise / 100.0;
      return calculated > subtotal ? subtotal : calculated;
    } else {
      final inputPaise = (inputValue * 100).round();
      final calculated = inputPaise / 100.0;
      return calculated > subtotal ? subtotal : calculated;
    }
  }

  /// Validates the input discount value. Returns null if valid, or an error message.
  static String? validateDiscount({
    required double subtotal,
    required SalesDiscountType type,
    required String text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return 'Please enter a discount value';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null) {
      return 'Enter a valid number';
    }
    if (parsed < 0) {
      return 'Discount cannot be negative';
    }
    if (parsed == 0) {
      return null;
    }
    if (subtotal <= 0) {
      return 'Discount cannot exceed the order subtotal.';
    }
    if (type == SalesDiscountType.percentage) {
      if (parsed > 100) {
        return 'Discount cannot exceed 100%';
      }
    } else {
      if (parsed > subtotal) {
        return 'Discount cannot exceed the order subtotal.';
      }
    }
    return null;
  }
}

class PosCartItem {
  final PosProduct product;
  int quantity;

  PosCartItem({required this.product, this.quantity = 1});

  int get totalItemPriceMinor => product.effectivePriceMinor * quantity;
  double get totalItemPrice => totalItemPriceMinor / 100.0;
}

enum SaleCatalogState {
  initializing,
  loading,
  readyWithData,
  readyEmpty,
  error,
}

enum SaleLocationState { loading, loaded, none }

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
  bool get _hasConcreteLocation {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final locId = _locationId;
    if (businessId == null ||
        businessId.isEmpty ||
        businessId.startsWith('biz_')) {
      return false;
    }
    if (locId == null || locId.trim().isEmpty || locId == 'all') {
      return false;
    }
    return _canUseSaleLocation(locId, businessId) &&
        (_businessLocations.isEmpty ||
            _businessLocations.any((l) => l.id == locId));
  }

  bool _canUseSaleLocation(String locationId, String? businessId) {
    final auth = AuthService.instance;
    final business = CurrentBusinessService.instance;
    final authorization = AuthorizationService.instance;
    return auth.hasValidSessionAccess &&
        businessId != null &&
        business.currentBusinessId == businessId &&
        business.currentInventoryLocationId != 'none' &&
        authorization.lastRefreshedUserId == auth.currentUser?.id &&
        authorization.lastRefreshedBusinessId == businessId &&
        authorization.hasLocationAccess(locationId, businessId: businessId);
  }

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

  void _bootstrapInitialLocationAndState() {
    final businessId =
        widget.initialBusinessId ??
        CurrentBusinessService.instance.currentBusinessId;

    // 1. Synchronously resolve cached locations if available
    List<StockLocation> locs = [];
    if (widget.initialLocations != null &&
        widget.initialLocations!.isNotEmpty) {
      locs = List.from(widget.initialLocations!);
    } else if (businessId != null && businessId.isNotEmpty) {
      locs = LocationRepository().getCachedLocations(
        businessId: businessId,
        onlyActive: true,
      );
    }
    if (locs.isNotEmpty) {
      _businessLocations = _saleLocations(businessId, locs);
    }

    // 2. Synchronously resolve authoritative location ID
    String? initialLoc =
        widget.initialLocationId ??
        ActiveSaleSession.instance.locationId ??
        CurrentBusinessService.instance.currentLocationId;
    if ((initialLoc == null || initialLoc.isEmpty || initialLoc == 'all') &&
        businessId != null &&
        businessId.isNotEmpty) {
      initialLoc = AppPreferencesService.instance.getCurrentLocationId(
        businessId,
      );
    }

    if (_businessLocations.isNotEmpty) {
      if (initialLoc != null &&
          _businessLocations.any((l) => l.id == initialLoc)) {
        _locationId = initialLoc;
        _locationState = SaleLocationState.loaded;
      } else {
        _locationId = _businessLocations.first.id;
        _locationState = SaleLocationState.loaded;
      }
    } else if (initialLoc != null &&
        initialLoc.isNotEmpty &&
        initialLoc != 'all' &&
        initialLoc != 'none' &&
        _canUseSaleLocation(initialLoc, businessId)) {
      _locationId = initialLoc;
      _locationState = SaleLocationState.loaded;
    } else {
      _locationState = SaleLocationState.loading;
    }
  }

  void _onBusinessOrLocationChanged() {
    if (!mounted) return;
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    if (_lastKnownBusinessId != null &&
        currentBiz != null &&
        currentBiz.isNotEmpty &&
        currentBiz != _lastKnownBusinessId) {
      _lastKnownBusinessId = currentBiz;
      _clearActiveSaleState(preserveLocation: false);
      _selectedCustomer = null;
      _selectedCustomerId = null;
      _customerPhone = null;
      _resumedSaleId = null;
      _businessLocations = [];
      _bootstrapInitialLocationAndState();
      _loadProducts();
      _triggerTaxQuote(immediate: true);
      _showToast('Switched business. Cart cleared for new tenant.');
      return;
    }
    _triggerTaxQuote(immediate: true);
    final serviceLoc = CurrentBusinessService.instance.currentLocationId;
    if (serviceLoc != null &&
        serviceLoc != _locationId &&
        _canUseSaleLocation(serviceLoc, currentBiz) &&
        _businessLocations.any((l) => l.id == serviceLoc)) {
      final loc = _businessLocations
          .where((l) => l.id == serviceLoc)
          .firstOrNull;
      setState(() {
        _locationId = serviceLoc;
      });
      ActiveSaleSession.instance.locationId = serviceLoc;
      ActiveSaleSession.instance.locationName = loc?.name;
      _loadProducts();
    } else {
      _loadProducts();
    }
  }

  void _onInventoryOrLocationChanged() {
    if (!mounted) return;
    _loadProducts();
  }

  Future<void> _selectLocation(String newLocId) async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (!_canUseSaleLocation(newLocId, businessId)) return;
    if (_locationId == newLocId &&
        CurrentBusinessService.instance.currentLocationId == newLocId) {
      return;
    }
    final loc = _businessLocations.where((l) => l.id == newLocId).firstOrNull;
    if (loc == null) return;

    setState(() {
      _locationId = loc.id;
    });

    CurrentBusinessService.instance.setCurrentLocationId(loc.id);
    ActiveSaleSession.instance.locationId = loc.id;
    ActiveSaleSession.instance.locationName = loc.name;
    if (businessId != null && businessId.isNotEmpty) {
      AppPreferencesService.instance.setCurrentLocationId(businessId, loc.id);
    }
    _persistActiveSession();

    // Invalidate and reload inventory availability for new location
    if (businessId != null && businessId.isNotEmpty) {
      try {
        final inventoryRepo = InventoryRepository();
        final productRepo = ProductRepository();
        final rawProducts = await productRepo.getProducts(
          businessId: businessId,
        );
        final activeProducts = rawProducts
            .where((p) => p.status == 'active')
            .toList();
        final summaries = await inventoryRepo.getProductInventorySummaries(
          businessId: businessId,
          locationId: loc.id,
          preloadedProducts: activeProducts,
        );
        if (mounted) {
          setState(() {
            _catalog = _catalog.map((p) {
              final s = summaries[p.id];
              return p.copyWith(
                stockCount: s?.availableQty ?? 0,
                highlightTag: s?.stockStatusLabel ?? 'Normal',
              );
            }).toList();
          });
        }
      } catch (e) {
        debugPrint('[NewSaleView] Error reloading summaries for location: $e');
      }
    }
  }

  Future<void> _loadProducts() async {
    if (!mounted) return;
    final actor = AuthService.authGeneration;
    setState(() {
      _isLoadingProducts = true;
      _productsError = null;
      _catalogState = _catalog.isEmpty
          ? SaleCatalogState.initializing
          : SaleCatalogState.loading;
    });
    try {
      var businessId = CurrentBusinessService.instance.currentBusinessId;
      if (businessId == null || businessId.isEmpty) {
        businessId = await CurrentBusinessService.instance
            .resolveCurrentBusinessId();
      }
      if (businessId == null || businessId.isEmpty) {
        try {
          businessId = await LocationRepository().resolveCurrentBusinessId();
        } catch (error, stackTrace) {
          AppLogger.swallowed('NewSaleView', 'Handled exception in LocationRepository', error, stackTrace);
        }
      }

      if (businessId == null || businessId.isEmpty) {
        if (mounted) {
          setState(() {
            _catalog = [];
            _businessLocations = [];
            _locationId = null;
            _isLoadingProducts = false;
            _locationState = SaleLocationState.none;
            _catalogState = SaleCatalogState.readyEmpty;
          });
        }
        return;
      }

      final locRepo = LocationRepository();
      List<StockLocation> locs = [];
      try {
        locs = await locRepo.getLocations(
          businessId: businessId,
          onlyActive: true,
        );
      } catch (e) {
        debugPrint('[NewSaleView] Error loading locations: $e');
        locs = locRepo.getCachedLocations(
          businessId: businessId,
          onlyActive: true,
        );
      }

      if (!mounted ||
          actor != AuthService.authGeneration ||
          businessId != CurrentBusinessService.instance.currentBusinessId)
        return;
      locs = _saleLocations(businessId, locs);

      if (locs.isEmpty) {
        ActiveSaleSession.instance.locationId = null;
        ActiveSaleSession.instance.locationName = null;
        if (mounted) {
          setState(() {
            _businessLocations = [];
            _locationId = null;
            _locationState = SaleLocationState.none;
            _catalog = [];
            _catalogState = SaleCatalogState.readyEmpty;
            _isLoadingProducts = false;
          });
        }
        return;
      }

      // Authoritative location selection
      // 1. Prefer CurrentBusinessService or saved preference location if valid among active locs.
      // 2. Otherwise auto-select if only 1 active location exists.
      // 3. Otherwise prefer saved session location if valid among active locs.
      // 4. Otherwise default to first active location if any.
      String? activeLocId;
      final serviceLoc =
          CurrentBusinessService.instance.currentLocationId ??
          AppPreferencesService.instance.getCurrentLocationId(businessId);
      if (serviceLoc != null && locs.any((l) => l.id == serviceLoc)) {
        activeLocId = serviceLoc;
      } else if (locs.length == 1) {
        activeLocId = locs.first.id;
      } else {
        final sessionLoc = _locationId ?? ActiveSaleSession.instance.locationId;
        if (sessionLoc != null && locs.any((l) => l.id == sessionLoc)) {
          activeLocId = sessionLoc;
        } else {
          activeLocId = locs.first.id;
        }
      }

      final activeLoc = locs.where((l) => l.id == activeLocId).firstOrNull;

      // Synchronize location downward across session and view state; only initialize global service if null
      if (CurrentBusinessService.instance.currentLocationId == null) {
        CurrentBusinessService.instance.setCurrentLocationId(activeLocId);
      }
      ActiveSaleSession.instance.locationId = activeLocId;
      ActiveSaleSession.instance.locationName = activeLoc?.name;
      _locationId = activeLocId;
      _businessLocations = locs;
      _locationState = SaleLocationState.loaded;

      final productRepo = ProductRepository();
      final inventoryRepo = InventoryRepository();
      final rawProducts = await productRepo.getProducts(businessId: businessId);
      final activeProducts = rawProducts
          .where((p) => p.status == 'active')
          .toList();

      final summariesMap = await inventoryRepo.getProductInventorySummaries(
        businessId: businessId,
        locationId: activeLocId,
        preloadedProducts: activeProducts,
      );

      final Map<String, String> categoryNames = {};
      final Map<String, String> collectionNames = {};
      final Map<String, String> brandNames = {};
      try {
        final cats = await CategoryRepository().getCategories(
          businessId: businessId,
        );
        for (final c in cats) {
          categoryNames[c.id] = c.name;
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('NewSaleView', 'Handled exception in CategoryRepository', error, stackTrace);
      }
      try {
        final colls = await CollectionRepository().getCollections(
          businessId: businessId,
        );
        for (final c in colls) {
          collectionNames[c.id] = c.name;
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('NewSaleView', 'Handled exception in CollectionRepository', error, stackTrace);
      }
      try {
        final brs = await BrandRepository().getBrands(businessId: businessId);
        for (final b in brs) {
          brandNames[b.id] = b.name;
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('NewSaleView', 'Handled exception in BrandRepository', error, stackTrace);
      }

      final discoveredCats = <String>{'All'};
      final discoveredColls = <String>{'All'};
      final discoveredColors = <String>{'All'};
      final discoveredSizes = <String>{'All'};

      for (final catName in categoryNames.values) {
        if (catName.trim().isNotEmpty) discoveredCats.add(catName.trim());
      }
      for (final collName in collectionNames.values) {
        if (collName.trim().isNotEmpty) discoveredColls.add(collName.trim());
      }

      final productImages = <String, String>{};
      try {
        final productIds = activeProducts.map((p) => p.id).toList();
        if (productIds.isNotEmpty) {
          SupabaseClient? sb;
          try {
            sb = Supabase.instance.client;
          } catch (error, stackTrace) {
            AppLogger.swallowed('NewSaleView', 'Handled exception in BrandRepository', error, stackTrace);
          }
          if (sb != null) {
            final mediaRows = await sb
                .from('product_media')
                .select('product_id, storage_path, is_primary')
                .inFilter('product_id', productIds)
                .order('is_primary', ascending: false);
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
      } catch (e) {
        debugPrint('[NewSaleView] media lookup fallback: $e');
      }

      final products = <PosProduct>[];
      for (final p in activeProducts) {
        final summary = summariesMap[p.id];
        final primaryVariant = summary != null && summary.variants.isNotEmpty
            ? summary.variants.first
            : null;
        if (primaryVariant == null) continue;
        final priceCents = primaryVariant.retailPriceCents > 0
            ? primaryVariant.retailPriceCents
            : primaryVariant.costPriceCents;
        if (priceCents <= 0) continue;

        final priceRupees = (priceCents / 100).round();
        final sku = primaryVariant.sku.isNotEmpty
            ? primaryVariant.sku
            : 'SKU: —';
        final vCount = summary?.variantCount ?? 0;

        String imgPath = productImages[p.id] ?? '';
        if (imgPath.isEmpty) {
          final fallbackMedia = ProductMediaRepository.instance
              .getMediaForProduct(p.id);
          if (fallbackMedia.isNotEmpty) {
            final primaryImg = ProductImageResolver.resolveVariantPrimaryImage(
              images: fallbackMedia,
            );
            imgPath = primaryImg?.remoteUrl ?? primaryImg?.storagePath ?? '';
          }
        }

        final catName = p.categoryId != null
            ? categoryNames[p.categoryId]
            : null;
        final collName = p.collectionId != null
            ? collectionNames[p.collectionId]
            : null;
        final brName = p.brandId != null ? brandNames[p.brandId] : null;
        final allVariants = summary?.variants ?? [];

        for (final v in allVariants) {
          if (v.color != null && v.color!.trim().isNotEmpty) {
            discoveredColors.add(v.color!.trim());
          }
          if (v.size != null && v.size!.trim().isNotEmpty) {
            discoveredSizes.add(v.size!.trim());
          }
        }

        products.add(
          PosProduct(
            id: p.id,
            title: p.name,
            variantSubtitle: '$sku • $vCount variant${vCount == 1 ? '' : 's'}',
            imageAsset: imgPath,
            price: priceRupees > 0 ? priceRupees : 0,
            stockCount: summary?.availableQty ?? 0,
            normalTags: p.tags,
            highlightTag: summary?.stockStatusLabel ?? 'Normal',
            variantId: primaryVariant.id,
            sku: primaryVariant.sku,
            costPrice: primaryVariant.costPriceCents > 0
                ? (primaryVariant.costPriceCents / 100).round()
                : 0,
            taxCategory: p.taxCategory,
            brandId: p.brandId,
            brandName: brName,
            categoryId: p.categoryId,
            categoryName: catName,
            collectionId: p.collectionId,
            collectionName: collName,
            variants: allVariants,
          ),
        );
      }
      if (mounted &&
          actor == AuthService.authGeneration &&
          businessId == CurrentBusinessService.instance.currentBusinessId &&
          _locationId == activeLocId &&
          _canUseSaleLocation(activeLocId, businessId)) {
        setState(() {
          _catalog = products;
          _summariesMap = summariesMap;
          _isLoadingProducts = false;
          _productsError = null;
          _catalogState = products.isEmpty
              ? SaleCatalogState.readyEmpty
              : SaleCatalogState.readyWithData;
          _availableCategories = discoveredCats.toList();
          _availableCollections = discoveredColls.toList();
          _availableColors = discoveredColors.toList();
          _availableSizes = discoveredSizes.toList();
          for (var i = 0; i < _cartItems.length; i++) {
            final matches = products.where(
              (product) =>
                  product.id == _cartItems[i].product.id &&
                  (product.variantId == null ||
                      product.variantId == _cartItems[i].product.variantId),
            );
            if (matches.isEmpty) continue;
            final catalogProduct = matches.first;
            _cartItems[i] = PosCartItem(
              product: catalogProduct.copyWith(
                price: _cartItems[i].product.price,
                stockCount: _resumedSaleId != null
                    ? _cartItems[i].product.stockCount
                    : catalogProduct.stockCount,
                variantId:
                    _cartItems[i].product.variantId ?? catalogProduct.variantId,
                sku: _cartItems[i].product.sku ?? catalogProduct.sku,
              ),
              quantity: _cartItems[i].quantity,
            );
          }
        });
        _executeSearch(
          query: _searchController.text,
          sequence: ++_searchSequence,
        );
        if (_cartItems.isNotEmpty) _triggerTaxQuote(immediate: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingProducts = false;
          _productsError = e.toString();
          _catalogState = SaleCatalogState.error;
        });
      }
    }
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

  void _onActiveSessionChanged() {
    if (!mounted || _skipSessionPersist) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _skipSessionPersist) return;
      setState(() {
        _restoreActiveSession();
      });
      _triggerTaxQuote(immediate: true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _restoreActiveSession() {
    final session = ActiveSaleSession.instance;
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    if (session.businessId != null &&
        session.businessId!.isNotEmpty &&
        currentBiz != null &&
        currentBiz.isNotEmpty &&
        session.businessId != currentBiz) {
      session.clear(preserveLocation: false);
      return;
    }
    _cartItems = session.lines
        .map(
          (line) => PosCartItem(
            product: PosProduct(
              id: line.productId,
              title: line.title,
              variantSubtitle: line.variantSubtitle,
              imageAsset: line.imageAsset,
              price: (line.unitPriceMinor / 100).round(),
              priceMinor: line.unitPriceMinor,
              stockCount: line.isCustom
                  ? 999999
                  : (line.availableQty ?? line.stockCount),
              normalTags: line.isCustom ? const ['Custom'] : const [],
              highlightTag: '',
              variantId: line.variantId,
              sku: line.sku,
              costPrice: (line.costPriceMinor / 100).round(),
              taxCategory: line.taxCategory,
              isCustom: line.isCustom,
            ),
            quantity: line.quantity,
          ),
        )
        .toList();
    _discountType = lineDiscountType(session.discountType);
    _discountInputValue = session.discountInput;
    _saleNote = session.note;
    _selectedCustomer = session.customerName;
    _selectedCustomerId = session.customerId;
    _customerPhone = session.customerPhone;
    _resumedSaleId = session.heldSaleId;
    _paymentState = session.paymentState;
    final savedLocation = session.locationId;
    if (savedLocation != null &&
        savedLocation.isNotEmpty &&
        _canUseSaleLocation(savedLocation, currentBiz)) {
      _locationId = savedLocation;
    }
  }

  SalesDiscountType lineDiscountType(String value) {
    return value == 'flat'
        ? SalesDiscountType.flat
        : SalesDiscountType.percentage;
  }

  void _persistActiveSession({bool triggerQuote = true}) {
    if (_skipSessionPersist) return;
    final activeLocName =
        _businessLocations
            .where((l) => l.id == _locationId)
            .firstOrNull
            ?.name ??
        ActiveSaleSession.instance.locationName;
    _skipSessionPersist = true;
    ActiveSaleSession.instance.save(
      lines: _cartItems
          .map(
            (item) => ActiveCartLine(
              productId: item.product.isCustom ? 'CUSTOM' : item.product.id,
              variantId: item.product.variantId,
              title: item.product.title,
              sku: item.product.sku ?? (item.product.isCustom ? 'CUSTOM' : ''),
              variantSubtitle: item.product.isCustom
                  ? 'Custom item'
                  : item.product.variantSubtitle,
              unitPriceMinor: item.product.effectivePriceMinor,
              quantity: item.quantity,
              stockCount: item.product.stockCount,
              availableQty: item.product.isCustom
                  ? null
                  : item.product.stockCount,
              costPriceMinor: (item.product.costPrice ?? 0) * 100,
              taxCategory: item.product.taxCategory,
              imageAsset: item.product.imageAsset,
              isCustom: item.product.isCustom,
            ),
          )
          .toList(),
      discountType: _discountType == SalesDiscountType.percentage
          ? 'percentage'
          : 'flat',
      discountInput: _discountInputValue,
      note: _saleNote,
      customerId: _selectedCustomerId,
      customerName: _selectedCustomer,
      customerPhone: _customerPhone,
      heldSaleId: _resumedSaleId,
      paymentState: _paymentState,
      locationId: _locationId,
      locationName: activeLocName,
      businessId: CurrentBusinessService.instance.currentBusinessId,
      operationId: ActiveSaleSession.instance.operationId,
      stockWarnings: ActiveSaleSession.instance.stockWarnings,
    );
    _skipSessionPersist = false;
    if (triggerQuote && mounted) {
      _triggerTaxQuote();
    }
  }

  void _clearActiveSaleState({bool preserveLocation = true}) {
    _cartItems.clear();
    _discountInputValue = 0.0;
    _discountType = SalesDiscountType.percentage;
    _saleNote = null;
    _selectedCustomer = null;
    _selectedCustomerId = null;
    _customerPhone = null;
    _resumedSaleId = null;
    _paymentState = const CartPaymentState();
    if (!preserveLocation) {
      _locationId = null;
    }
    _skipSessionPersist = true;
    ActiveSaleSession.instance.clear(preserveLocation: preserveLocation);
    _skipSessionPersist = false;
    if (mounted) {
      _triggerTaxQuote();
    }
  }

  List<CatalogSearchMatchItem<PosProduct>> get _displayedMatches {
    if (_searchResult != null) {
      return _searchResult!.items;
    }
    final catalogQuery = CatalogSearchQuery(
      query: _searchController.text,
      category: _selectedCategory,
      collection: _selectedCollection,
      color: _selectedColor,
      size: _selectedSize,
      sortBy: _selectedSort,
      onlyActive: true,
    );
    return _catalogSearchRepo
        .searchInMemory<PosProduct>(catalog: _catalog, query: catalogQuery)
        .items;
  }

  void _onSearchChanged(String text) {
    final currentSeq = ++_searchSequence;
    _searchDebounceTimer?.cancel();
    if (text.trim().isEmpty) {
      _executeSearch(query: '', sequence: currentSeq);
      return;
    }
    setState(() {
      _isSearching = true;
    });
    _searchDebounceTimer = Timer(const Duration(milliseconds: 200), () {
      _executeSearch(query: text, sequence: currentSeq);
    });
  }

  void _clearSearch() {
    _searchDebounceTimer?.cancel();
    _searchController.clear();
    _searchFocusNode.requestFocus();
    _executeSearch(query: '', sequence: ++_searchSequence);
  }

  void _executeSearch({required String query, required int sequence}) {
    if (sequence != _searchSequence) return;
    if (!mounted) return;

    final catalogQuery = CatalogSearchQuery(
      query: query,
      category: _selectedCategory,
      collection: _selectedCollection,
      color: _selectedColor,
      size: _selectedSize,
      sortBy: _selectedSort,
      onlyActive: true,
    );

    final results = _catalogSearchRepo.searchInMemory<PosProduct>(
      catalog: _catalog,
      query: catalogQuery,
    );

    if (sequence != _searchSequence) return;
    if (!mounted) return;

    setState(() {
      _searchResult = results;
      _isSearching = false;
      _keyboardSelectedIndex = -1;
    });
  }

  void _onFilterChanged() {
    _executeSearch(query: _searchController.text, sequence: ++_searchSequence);
  }

  void _focusSearchField() {
    _searchFocusNode.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  void _handleEscapeKey() {
    if (_searchController.text.isNotEmpty) {
      _clearSearch();
    } else {
      if (_keyboardSelectedIndex >= 0) {
        setState(() => _keyboardSelectedIndex = -1);
      }
      _searchFocusNode.unfocus();
    }
  }

  void _handleArrowDown() {
    final matches = _displayedMatches;
    if (matches.isEmpty) return;
    setState(() {
      if (_keyboardSelectedIndex < matches.length - 1) {
        _keyboardSelectedIndex++;
      }
    });
  }

  void _handleArrowUp() {
    final matches = _displayedMatches;
    if (matches.isEmpty) return;
    setState(() {
      if (_keyboardSelectedIndex > 0) {
        _keyboardSelectedIndex--;
      }
    });
  }

  void _handleSearchSubmit([String? text]) {
    final matches = _displayedMatches;
    if (matches.isEmpty) return;

    CatalogSearchMatchItem<PosProduct> target;
    if (_keyboardSelectedIndex >= 0 &&
        _keyboardSelectedIndex < matches.length) {
      target = matches[_keyboardSelectedIndex];
    } else {
      target = matches.first;
    }

    if (target.item.stockCount > 0 && _locationId != null) {
      _handleProductAdd(target.item, matchedVariant: target.matchedVariant);
    }
  }

  double get _subtotal {
    double sum = 0.0;
    for (final item in _cartItems) {
      sum += item.totalItemPrice;
    }
    return sum;
  }

  double get _calculatedDiscountAmount {
    return SalesDiscountCalculator.calculateDiscountAmount(
      subtotal: _subtotal,
      type: _discountType,
      inputValue: _discountInputValue,
    );
  }

  bool get _cartHasDecimals {
    return (_quotedDiscount % 1 != 0) ||
        (_quotedSubtotal % 1 != 0) ||
        (_taxAmount % 1 != 0) ||
        (_totalAmount % 1 != 0);
  }

  double get _taxableSubtotal {
    final taxable = _subtotal - _calculatedDiscountAmount;
    return taxable > 0 ? taxable : 0.0;
  }

  bool get _isUnregisteredGst {
    final country =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    return country.toUpperCase() == 'IN' &&
        _currentQuote != null &&
        !_currentQuote!.gstRegistered;
  }

  String get _taxLabel {
    final country =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    final quote = _currentQuote;
    final isIndia = country.toUpperCase() == 'IN';

    if (quote != null && isIndia) {
      if (!quote.gstRegistered) {
        return 'GST';
      }
      final rates = quote.distinctNonZeroTaxRates;
      if (rates.length == 1) {
        final rateStr = rates.first.toStringAsFixed(
          rates.first % 1 == 0 ? 0 : 1,
        );
        return 'GST ($rateStr%)';
      }
      return 'Tax (GST)';
    }

    switch (country.toUpperCase()) {
      case 'IN':
        return 'Tax (GST)';
      case 'US':
        return 'Tax (Sales Tax)';
      case 'GB':
      case 'AE':
      case 'FR':
      case 'IT':
        return 'Tax (VAT)';
      case 'AU':
      case 'SG':
        return 'Tax (GST)';
      default:
        return 'Tax';
    }
  }

  /// Authoritative server-quoted tax amount.
  double get _taxAmount {
    if (_currentQuote != null) {
      return _currentQuote!.tax;
    }
    return 0.0;
  }

  /// Authoritative total amount from server quote if valid, or fallback to taxable subtotal.
  double get _totalAmount {
    if (_currentQuote != null &&
        (_currentQuote!.totalMinor > 0 || _taxableSubtotal == 0)) {
      return _currentQuote!.total;
    }
    final raw = _taxableSubtotal + _taxAmount;
    return raw > 0 ? raw : 0.0;
  }

  int get _totalAmountMinor =>
      _currentQuote?.totalMinor ?? (_totalAmount * 100).round();

  bool get _hasValidQuote =>
      _quoteState == QuoteState.valid && _currentQuote != null;

  double get _quotedSubtotal {
    if (_currentQuote != null &&
        (_currentQuote!.subtotalMinor > 0 || _subtotal == 0)) {
      return _currentQuote!.subtotal;
    }
    return _subtotal;
  }

  double get _quotedDiscount {
    if (_currentQuote != null &&
        (_currentQuote!.discountMinor > 0 || _calculatedDiscountAmount == 0)) {
      return _currentQuote!.discount;
    }
    return _calculatedDiscountAmount;
  }

  void _mutateCart(VoidCallback mutation) {
    if (!mounted) return;
    setState(mutation);
    _triggerTaxQuote();
  }

  /// Initiates a debounced quote request against the authoritative backend tax engine.
  void _triggerTaxQuote({bool immediate = false}) {
    if (!mounted) return;
    // If cart is empty, reset quote immediately
    if (_cartItems.isEmpty) {
      _quoteDebounceTimer?.cancel();
      _quoteRevision++;
      if (!mounted) return;
      setState(() {
        _currentQuote = const SaleQuote(
          currencyCode: 'INR',
          subtotalMinor: 0,
          discountMinor: 0,
          taxableAmountMinor: 0,
          taxMinor: 0,
          totalMinor: 0,
          gstRegistered: false,
          lines: [],
        );
        _quoteState = QuoteState.valid;
        _quoteErrorMessage = null;
      });
      return;
    }

    // Immediately mark current quote as stale, but preserve _currentQuote
    // so the UI retains the previous valid quote and does not flash GST ₹0.
    _quoteRevision++;
    if (!mounted) return;
    setState(() {
      _quoteState = QuoteState.stale;
      _quoteErrorMessage = null;
    });

    _quoteDebounceTimer?.cancel();
    if (immediate) {
      _executeTaxQuote();
    } else {
      _quoteDebounceTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _executeTaxQuote();
      });
    }
  }

  Future<void> _executeTaxQuote() async {
    if (!mounted) return;
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (businessId == null ||
        businessId.isEmpty ||
        businessId.startsWith('biz_')) {
      if (!mounted) return;
      setState(() {
        _currentQuote = null;
        _quoteState = QuoteState.error;
        _quoteErrorMessage = 'Select a business before calculating taxes.';
      });
      return;
    }

    final thisRevision = ++_quoteRevision;
    if (!mounted) return;
    setState(() {
      _quoteState = QuoteState.loading;
      _quoteErrorMessage = null;
    });

    final itemsPayload = _buildItemsPayload();
    final discountTypeStr = _discountType == SalesDiscountType.percentage
        ? 'percentage'
        : 'flat';
    final flatMinor = _discountType == SalesDiscountType.flat
        ? (_discountInputValue * 100).round()
        : 0;

    final result = await _salesRepository.quoteSaleTaxAndTotal(
      businessId: businessId,
      items: itemsPayload,
      discountType: discountTypeStr,
      discountRate: _discountType == SalesDiscountType.percentage
          ? _discountInputValue
          : 0.0,
      flatDiscountMinor: flatMinor,
    );

    if (!mounted || thisRevision != _quoteRevision) {
      // Obsolete / superseded response, ignore it
      return;
    }

    setState(() {
      if (result.success && result.quote != null) {
        _currentQuote = result.quote;
        _quoteState = QuoteState.valid;
        _quoteErrorMessage = null;
      } else {
        _currentQuote = null;
        _quoteState = QuoteState.error;
        _quoteErrorMessage =
            result.errorMessage ??
            "We couldn't calculate the sale total. Please retry before completing the sale.";
      }
    });
  }

  List<PosCartItem> get _stockShortages => _cartItems
      .where(
        (item) =>
            !item.product.isCustom && item.quantity > item.product.stockCount,
      )
      .toList();

  Widget _buildStockChangedNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFF5D0A9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Stock changed since this sale was held.',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF9A3412),
            ),
          ),
          const SizedBox(height: 6),
          for (final item in _stockShortages)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${item.product.title}\nRequested: ${item.quantity}\nAvailable: ${item.product.stockCount}',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  height: 1.35,
                  color: const Color(0xFF7C2D12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _buildItemsPayload() {
    return _cartItems.map((item) {
      final unitPriceMinor = item.product.effectivePriceMinor;
      final lineSubtotalMinor = unitPriceMinor * item.quantity;
      final lineDiscountMinor = _subtotal > 0
          ? ((lineSubtotalMinor / (_subtotal * 100)) *
                    (_calculatedDiscountAmount * 100))
                .round()
          : 0;
      final taxableMinor = lineSubtotalMinor - lineDiscountMinor;
      if (item.product.isCustom) {
        return {
          'line_type': 'custom',
          'product_id': null,
          'variant_id': null,
          'sku_snapshot': 'CUSTOM',
          'product_name_snapshot': item.product.title,
          'name': item.product.title,
          'variant_title_snapshot': null,
          'quantity': item.quantity,
          'unit_price_minor': unitPriceMinor,
          'unit_cost_minor': 0,
          'discount_minor': lineDiscountMinor,
          'taxable_amount_minor': taxableMinor,
          'tax_minor': 0,
          'line_total_minor': taxableMinor,
          'tax_category_snapshot': item.product.taxCategory ?? 'standard',
        };
      }
      return {
        'line_type': 'catalog',
        'product_id': item.product.id,
        'variant_id': item.product.variantId,
        'sku_snapshot': item.product.sku ?? 'TS-SKU',
        'product_name_snapshot': item.product.title,
        'name': item.product.title,
        'variant_title_snapshot': _getVariantTagline(item.product),
        'quantity': item.quantity,
        'unit_price_minor': unitPriceMinor,
        'unit_cost_minor': (item.product.costPrice ?? 0) * 100,
        'discount_minor': lineDiscountMinor,
        'taxable_amount_minor': taxableMinor,
        'tax_minor': 0,
        'line_total_minor': taxableMinor,
        'tax_category_snapshot': item.product.taxCategory ?? 'standard',
      };
    }).toList();
  }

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

  void _addToCart(PosProduct product) {
    if (_locationId == null) {
      _showToast(
        'Cannot add items: No location configured for this business.',
        isError: true,
      );
      return;
    }
    _mutateCart(() {
      final index = _cartItems.indexWhere(
        (item) =>
            item.product.id == product.id &&
            item.product.variantId == product.variantId,
      );
      if (index >= 0) {
        if (_cartItems[index].quantity >= product.stockCount) {
          _showToast(
            '${product.title} (${_getVariantTagline(product)}) only has ${product.stockCount} units available.',
          );
          return;
        }
        _cartItems[index].quantity += 1;
      } else {
        if (product.stockCount <= 0) {
          _showToast('${product.title} is out of stock.');
          return;
        }
        _cartItems.add(PosCartItem(product: product, quantity: 1));
      }
    });

    _showToast('Added ${product.title} to cart');
  }

  void _handleProductAdd(PosProduct product, {ProductVariant? matchedVariant}) {
    if (_locationId == null) {
      _showToast(
        'Cannot add items: No location configured for this business.',
        isError: true,
      );
      return;
    }

    final summary = _summariesMap[product.id];
    final variants = summary?.variants ?? product.variants;

    if (variants.length > 1) {
      _showVariantSelectionModal(
        product,
        variants,
        prioritizedVariant: matchedVariant,
        searchQuery: _searchController.text,
      );
      return;
    }

    if (matchedVariant != null) {
      final priceRupees = matchedVariant.retailPriceCents > 0
          ? (matchedVariant.retailPriceCents / 100).round()
          : (matchedVariant.costPriceCents / 100).round();
      _addToCart(
        product.copyWith(
          variantId: matchedVariant.id,
          sku: matchedVariant.sku,
          price: priceRupees > 0 ? priceRupees : product.price,
        ),
      );
      return;
    }

    _addToCart(product);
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

  void _incrementCartItem(int index) {
    final item = _cartItems[index];
    if (!item.product.isCustom && item.quantity >= item.product.stockCount) {
      _showToast(
        '${item.product.title} only has ${item.product.stockCount} units available.',
      );
      return;
    }
    _mutateCart(() {
      _cartItems[index].quantity += 1;
    });
  }

  void _decrementCartItem(int index) {
    _mutateCart(() {
      if (_cartItems[index].quantity > 1) {
        _cartItems[index].quantity -= 1;
      } else {
        final removedTitle = _cartItems[index].product.title;
        _cartItems.removeAt(index);
        _showToast('Removed $removedTitle from cart');
      }
    });
  }

  void _clearCart() {
    if (_cartItems.isEmpty) return;
    setState(_clearActiveSaleState);
    _showToast('Cart cleared');
  }

  void _showToast(String message, {String? detail, bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_rounded,
              color: isError
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
                  ),
                  if (detail != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFFE7E5E4),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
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
                    // Left Section: Catalog, Search & Quick Actions
                    Expanded(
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
                            _buildProductList(),
                            const SizedBox(height: 24),
                            _buildQuickActionsSection(),
                            const SizedBox(height: 32),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),

                    // Right Section: Active Cart Card (fixed width 380-420px)
                    SizedBox(width: 390, child: _buildActiveCartCard()),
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

  Widget _buildNoLocationBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCD34D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB45309),
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No Location Configured',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'This business has no active inventory locations. Sales and stock tracking require at least one location.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 1. CATALOG HEADER: "Add Items to Sale" & Location Selector
  // ========================================================
  Widget _buildCatalogHeader() {
    final activeLoc = _businessLocations
        .where((l) => l.id == _locationId)
        .firstOrNull;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (widget.onBackToOverview != null) ...[
              InkWell(
                onTap: widget.onBackToOverview,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFDFD6C9)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.arrow_back_rounded,
                        size: 14,
                        color: Color(0xFF5A5248),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Overview',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF5A5248),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 4,
                children: [
                  Text(
                    'Add Items to Sale',
                    style: GoogleFonts.inter(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                      letterSpacing: -0.2,
                    ),
                  ),
                  Text(
                    'Search, scan or browse products',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6E665B),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _buildLocationSelector(activeLoc),
          ],
        );
      },
    );
  }

  Widget _buildLocationSelector(StockLocation? activeLoc) {
    if (_locationState == SaleLocationState.loading ||
        (_businessLocations.isEmpty &&
            _locationState != SaleLocationState.none)) {
      return Container(
        key: const Key('sales_location_selector_loading'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E0D8)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: Color(0xFF8C7355),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Loading location...',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF756D62),
              ),
            ),
          ],
        ),
      );
    }

    if (_locationState == SaleLocationState.none ||
        _businessLocations.isEmpty) {
      return Container(
        key: const Key('sales_location_selector'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.location_off_outlined,
              size: 14,
              color: Color(0xFFDC2626),
            ),
            const SizedBox(width: 6),
            Text(
              'No Location',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
        ),
      );
    }

    if (_businessLocations.length == 1) {
      final loc = _businessLocations.first;
      return Container(
        key: const Key('sales_location_selector'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E0D8)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.storefront_outlined,
              size: 15,
              color: Color(0xFF8C7355),
            ),
            const SizedBox(width: 6),
            Text(
              loc.name,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Active',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF059669),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final selectedId = _locationId ?? _businessLocations.first.id;
    return Container(
      key: const Key('sales_location_selector'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E0D8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _businessLocations.any((l) => l.id == selectedId)
              ? selectedId
              : _businessLocations.first.id,
          icon: const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Color(0xFF8C7355),
            ),
          ),
          isDense: true,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          items: _businessLocations.map((loc) {
            return DropdownMenuItem<String>(
              value: loc.id,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.storefront_outlined,
                    size: 14,
                    color: Color(0xFF8C7355),
                  ),
                  const SizedBox(width: 6),
                  Text(loc.name),
                ],
              ),
            );
          }).toList(),
          onChanged: (newLocId) {
            if (newLocId != null) {
              _selectLocation(newLocId);
            }
          },
        ),
      ),
    );
  }

  // ========================================================
  // 2. SEARCH BAR & SCANNER BARCODE BUTTON
  // ========================================================
  Widget _buildSearchAndBarcodeBar() {
    final isBarcodeReady =
        _locationState == SaleLocationState.loaded &&
        _catalogState != SaleCatalogState.initializing &&
        _catalogState != SaleCatalogState.loading;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDFD7CC)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 20, color: Color(0xFF8C8478)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              onChanged: _onSearchChanged,
              onSubmitted: _handleSearchSubmit,
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF1E1C1A),
                fontWeight: FontWeight.w400,
              ),
              decoration: InputDecoration(
                hintText: 'Search product, SKU or scan barcode...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: const Color(0xFFA1978A),
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (_isSearching)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.0),
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFBA8A55),
                ),
              ),
            ),
          if (_searchController.text.isNotEmpty) ...[
            if (_searchResult != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5EFE6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_displayedMatches.length} found',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF8C7355),
                  ),
                ),
              ),
            InkWell(
              onTap: _clearSearch,
              borderRadius: BorderRadius.circular(12),
              child: const Padding(
                padding: EdgeInsets.all(4.0),
                child: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: Color(0xFF8C8478),
                ),
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
              decoration: BoxDecoration(
                color: const Color(0xFFF5EFE6),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFE4D9C8)),
              ),
              child: Text(
                'Ctrl+K',
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF8C7355),
                ),
              ),
            ),
          ],
          const SizedBox(width: 12),

          // Scan Button
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isBarcodeReady ? _simulateBarcodeScan : null,
              borderRadius: BorderRadius.circular(6),
              child: Opacity(
                opacity: isBarcodeReady ? 1.0 : 0.5,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFBF8F4),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFDFD4C5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.view_week_outlined,
                        size: 17,
                        color: Color(0xFF332D26),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Scan',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF332D26),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Barcode Ready Indicator Pill
          Container(
            key: const Key('barcode_status_pill'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isBarcodeReady
                  ? const Color(0xFFEAF7EE)
                  : const Color(0xFFF7F4EF),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isBarcodeReady
                    ? const Color(0xFFC3E6CB)
                    : const Color(0xFFE4D9CA),
              ),
            ),
            child: Text(
              isBarcodeReady
                  ? 'Barcode Ready'
                  : (_locationState == SaleLocationState.none
                        ? 'Scanner Inactive'
                        : 'Initializing Scanner...'),
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: isBarcodeReady ? FontWeight.w600 : FontWeight.w500,
                color: isBarcodeReady
                    ? const Color(0xFF1E7E34)
                    : const Color(0xFF8A8275),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _simulateBarcodeScan() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE2D6C5)),
        ),
        title: Row(
          children: [
            const Icon(
              Icons.qr_code_scanner_rounded,
              color: Color(0xFFBA8A55),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Hardware Barcode Scanner',
              style: GoogleFonts.inter(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hardware USB/Bluetooth scanner is active and listening for barcode signals.',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: const Color(0xFF5F574E),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE3DACD)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    color: Color(0xFF1E7E34),
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _catalog.isNotEmpty
                        ? 'Simulate scan: ${_catalog.first.title}'
                        : 'Simulate barcode scan (no products)',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF7A7268)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _catalog.isEmpty
                ? null
                : () {
                    Navigator.pop(ctx);
                    _addToCart(_catalog[0]);
                  },
            child: Text(
              'Simulate Scan Event',
              style: GoogleFonts.inter(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 3. FILTER TOOLBAR: Category, Collection, Color, Size, Sort, Grid/List
  // ========================================================
  Widget _buildFilterToolbar() {
    final hasActiveFilter =
        _selectedCategory != 'All' ||
        _selectedCollection != 'All' ||
        _selectedColor != 'All' ||
        _selectedSize != 'All' ||
        _selectedSort != 'Popular';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFilterDropdown(
            label: 'Category',
            value: _selectedCategory,
            options: _availableCategories,
            onSelected: (val) {
              setState(() => _selectedCategory = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Collection',
            value: _selectedCollection,
            options: _availableCollections,
            onSelected: (val) {
              setState(() => _selectedCollection = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Color',
            value: _selectedColor,
            options: _availableColors,
            onSelected: (val) {
              setState(() => _selectedColor = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Size',
            value: _selectedSize,
            options: _availableSizes,
            onSelected: (val) {
              setState(() => _selectedSize = val);
              _onFilterChanged();
            },
          ),
          if (hasActiveFilter) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: () {
                setState(() {
                  _selectedCategory = 'All';
                  _selectedCollection = 'All';
                  _selectedColor = 'All';
                  _selectedSize = 'All';
                  _selectedSort = 'Popular';
                });
                _onFilterChanged();
              },
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5EFE6),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE4D9C8)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.restart_alt_rounded,
                      size: 14,
                      color: Color(0xFF8C7355),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Reset',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF8C7355),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(width: 16),

          // Sort By
          _buildFilterDropdown(
            label: 'Sort: $_selectedSort',
            value: _selectedSort,
            options: const [
              'Popular',
              'Price: Low to High',
              'Price: High to Low',
              'Stock Level',
            ],
            onSelected: (val) {
              setState(() => _selectedSort = val);
              _onFilterChanged();
            },
            isSort: true,
          ),
          const SizedBox(width: 10),

          // Grid / List Toggle
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.9),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFDFD6C9)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => setState(() => _isGridView = true),
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(5),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    color: _isGridView
                        ? const Color(0xFFEFE8DD)
                        : Colors.transparent,
                    child: Icon(
                      Icons.grid_view_rounded,
                      size: 16,
                      color: _isGridView
                          ? const Color(0xFF1E1C1A)
                          : const Color(0xFF8A8276),
                    ),
                  ),
                ),
                Container(width: 1, height: 16, color: const Color(0xFFDFD6C9)),
                InkWell(
                  onTap: () => setState(() => _isGridView = false),
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(5),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    color: !_isGridView
                        ? const Color(0xFFEFE8DD)
                        : Colors.transparent,
                    child: Icon(
                      Icons.format_list_bulleted_rounded,
                      size: 16,
                      color: !_isGridView
                          ? const Color(0xFF1E1C1A)
                          : const Color(0xFF8A8276),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onSelected,
    bool isSort = false,
  }) {
    return PopupMenuButton<String>(
      onSelected: onSelected,
      color: const Color(0xFFFAF7F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFDFD4C5)),
      ),
      itemBuilder: (ctx) => options.map((opt) {
        final isSelected = (opt == value) || (isSort && label.contains(opt));
        return PopupMenuItem<String>(
          value: opt,
          height: 36,
          child: Row(
            children: [
              Text(
                opt,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? const Color(0xFF1E1C1A)
                      : const Color(0xFF4A4237),
                ),
              ),
              if (isSelected) ...[
                const Spacer(),
                const Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: Color(0xFFBA8A55),
                ),
              ],
            ],
          ),
        );
      }).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFDFD6C9)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF474035),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Color(0xFF6B6358),
            ),
          ],
        ),
      ),
    );
  }

  // ========================================================
  // 4. PRODUCT LIST / GRID CARDS
  // ========================================================
  Widget _buildProductList() {
    // 1. Error state
    if (_catalogState == SaleCatalogState.error && _catalog.isEmpty) {
      return _buildCatalogErrorState();
    }

    // 2. Initializing or Loading state (when no products loaded yet)
    if ((_catalogState == SaleCatalogState.initializing ||
            _catalogState == SaleCatalogState.loading ||
            _isLoadingProducts) &&
        _catalog.isEmpty) {
      return _buildCatalogSkeletonLoading();
    }

    // 3. Genuine empty catalog or filtered empty
    final matches = _displayedMatches;
    if (matches.isEmpty) {
      return _buildCatalogEmptyState();
    }

    // 4. Products list / grid
    if (_isGridView) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        itemCount: matches.length,
        itemBuilder: (context, index) => _buildProductGridCard(
          matches[index],
          isSelected: index == _keyboardSelectedIndex,
        ),
      );
    }

    return Column(
      children: List.generate(matches.length, (index) {
        final match = matches[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _buildProductListCard(
            match,
            isSelected: index == _keyboardSelectedIndex,
          ),
        );
      }),
    );
  }

  Widget _buildCatalogSkeletonLoading() {
    final activeLoc = _businessLocations
        .where((l) => l.id == _locationId)
        .firstOrNull;
    final locName =
        activeLoc?.name ?? ActiveSaleSession.instance.locationName ?? 'store';

    return Container(
      key: const Key('sales_catalog_loading_skeleton'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 4),
            child: Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: Color(0xFF8C7355),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Loading products for $locName...',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7A7268),
                  ),
                ),
              ],
            ),
          ),
          ...List.generate(3, (index) => _buildSkeletonItemCard()),
        ],
      ),
    );
  }

  Widget _buildSkeletonItemCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9E0D3)),
      ),
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFFF3EDE4),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 140,
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFE8DE),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 90,
                  height: 11,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3ECE2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 60,
                  height: 11,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F2EB),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 50,
                height: 14,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFE8DE),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: 70,
                height: 11,
                decoration: BoxDecoration(
                  color: const Color(0xFFF5EFE7),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogErrorState() {
    return Container(
      key: const Key('sales_catalog_error_state'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 44,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(height: 12),
          Text(
            'Unable to load products',
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF332D26),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _productsError != null && _productsError!.isNotEmpty
                ? 'A network or server error occurred. Please try again.'
                : 'Unable to retrieve store catalog for this location.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF7A7268),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _loadProducts,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF332D26),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogEmptyState() {
    final isFiltered =
        _searchController.text.trim().isNotEmpty ||
        _selectedCategory != 'All' ||
        _selectedCollection != 'All' ||
        _selectedColor != 'All' ||
        _selectedSize != 'All';

    return Container(
      key: const Key('sales_catalog_empty_state'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(
            isFiltered ? Icons.search_off_rounded : Icons.inventory_2_outlined,
            size: 44,
            color: const Color(0xFFA1978A),
          ),
          const SizedBox(height: 12),
          Text(
            isFiltered ? 'No matching products found' : 'No products available',
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF332D26),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isFiltered
                ? 'Try adjusting your search query or filters.'
                : 'No active products available in this store.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF7A7268),
            ),
          ),
          if (isFiltered) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _selectedCategory = 'All';
                  _selectedCollection = 'All';
                  _selectedColor = 'All';
                  _selectedSize = 'All';
                  _selectedSort = 'Popular';
                });
                _clearSearch();
              },
              icon: const Icon(Icons.clear_all_rounded, size: 16),
              label: const Text('Clear Search & Filters'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF332D26),
                side: const BorderSide(color: Color(0xFFDFD4C5)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ],
        ],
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

  // ========================================================
  // 5. QUICK ACTIONS SECTION: Custom Item, Discount, Note, Split Payment
  // ========================================================
  Widget _buildQuickActionsSection() {
    final isLocationReady = _locationState == SaleLocationState.loaded;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quick Actions',
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E1C1A),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildQuickActionButton(
                icon: Icons.add_rounded,
                label: 'Create Custom Item',
                isEnabled: isLocationReady,
                onTap: isLocationReady ? _showCreateCustomItemDialog : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildQuickActionButton(
                icon: Icons.percent_rounded,
                label: _quotedDiscount > 0 ? 'Edit Discount' : 'Apply Discount',
                isActive: _quotedDiscount > 0,
                onTap: _showApplyDiscountDialog,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildQuickActionButton(
                icon: Icons.note_alt_outlined,
                label: (_saleNote != null && _saleNote!.isNotEmpty)
                    ? 'Edit Note'
                    : 'Add Note',
                isActive: _saleNote != null && _saleNote!.isNotEmpty,
                onTap: _showAddNoteDialog,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child:
                  (_paymentState.mode == PaymentMode.split &&
                      _paymentState.isConfirmed)
                  ? _buildConfirmedSplitQuickAction()
                  : _buildQuickActionButton(
                      icon: Icons.call_split_rounded,
                      label: 'Split Payment',
                      isEnabled: _cartItems.isNotEmpty,
                      onTap: _cartItems.isNotEmpty
                          ? () => _showSplitPaymentDialog()
                          : null,
                    ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConfirmedSplitQuickAction() {
    final currentTotalMinor = _totalAmountMinor;
    final isStale = _paymentState.isStale(currentTotalMinor);
    final remainingMinor =
        currentTotalMinor - _paymentState.totalAllocatedMinor;
    final remainingFormatted = (remainingMinor.abs() / 100).toStringAsFixed(
      _cartHasDecimals ? 2 : 0,
    );

    return InkWell(
      onTap: () => _showSplitPaymentDialog(),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isStale ? const Color(0xFFFFF4E5) : const Color(0xFFF3ECE1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isStale ? const Color(0xFFE07A5F) : const Color(0xFFBA8A55),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  isStale
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 14,
                  color: isStale
                      ? const Color(0xFFC84C0C)
                      : const Color(0xFF1E7E34),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    isStale ? 'Split (Needs Update)' : 'Split Payment ✓',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isStale
                          ? const Color(0xFFC84C0C)
                          : const Color(0xFF181513),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  'Edit Split',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFBA8A55),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: _paymentState.allocations.map((a) {
                return Text(
                  '${a.displayName} ₹${_formatCurrency(a.amount, showDecimals: _cartHasDecimals)}',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B6358),
                  ),
                );
              }).toList(),
            ),
            if (isStale) ...[
              const SizedBox(height: 2),
              Text(
                'Remaining: ₹$remainingFormatted',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFC84C0C),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool isActive = false,
    bool isEnabled = true,
  }) {
    final effectiveEnabled = isEnabled && onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: effectiveEnabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: Opacity(
          opacity: effectiveEnabled ? 1.0 : 0.5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: isActive
                  ? const Color(0xFFF5F0E8)
                  : Colors.white.withOpacity(0.95),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isActive
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFFE4DAD0),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2A231A).withOpacity(0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: isActive
                          ? const Color(0xFF8A6030)
                          : const Color(0xFFBA8A55),
                    ),
                    if (isActive)
                      Positioned(
                        top: -2,
                        right: -2,
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF1E7E34),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive
                          ? const Color(0xFF8A6030)
                          : const Color(0xFF332D26),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 6. RIGHT COLUMN: ACTIVE CART CARD
  // ========================================================
  Widget _buildActiveCartCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE4DAD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: Active Cart (X items) + Cle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Active Cart (${_cartItems.length} items)',
                  style: GoogleFonts.inter(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: _clearCart,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    'Clear All',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8C281F),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Customer Tag Pill
          if (_selectedCustomer != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF7F2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE2D6C5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.person_outline_rounded,
                    size: 16,
                    color: Color(0xFF5A5248),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      key: const Key('customer_pill_open_dialog'),
                      onTap: _showSelectCustomerDialog,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedCustomer!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2C2720),
                            ),
                          ),
                          if (_customerPhone != null &&
                              _customerPhone!.isNotEmpty)
                            Text(
                              _customerPhone!,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: const Color(0xFF7A7268),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('change_customer_button'),
                    onPressed: _showSelectCustomerDialog,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Change',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFBA8A55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    key: const Key('remove_customer_button'),
                    onTap: () {
                      setState(() {
                        _selectedCustomer = null;
                        _selectedCustomerId = null;
                        _customerPhone = null;
                      });
                      _persistActiveSession();
                      _showToast('Customer unlinked from sale');
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: const Padding(
                      padding: EdgeInsets.all(2.0),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: Color(0xFF7A7268),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            InkWell(
              key: const Key('attach_customer_button'),
              onTap: _showSelectCustomerDialog,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF7F2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFFE2D6C5),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.person_add_alt_1_outlined,
                      size: 16,
                      color: Color(0xFFBA8A55),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Attach Customer...',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF7A7268),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          if (_stockShortages.isNotEmpty) ...[
            _buildStockChangedNotice(),
            const SizedBox(height: 12),
          ],

          // Cart Items List
          if (_cartItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: Column(
                  children: [
                    const Icon(
                      Icons.shopping_bag_outlined,
                      size: 36,
                      color: Color(0xFFA1978A),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Your cart is empty',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF332D26),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Click "Add" on any product to begin sale',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF8A8276),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _cartItems.length,
              separatorBuilder: (context, index) => const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: Color(0xFFEFE8DE)),
              ),
              itemBuilder: (context, index) {
                final item = _cartItems[index];
                return Row(
                  children: [
                    // Item thumbnail (46x46)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 44,
                        height: 44,
                        color: const Color(0xFFF7F4EF),
                        child: item.product.isCustom
                            ? const Icon(
                                Icons.receipt_long_outlined,
                                size: 20,
                                color: Color(0xFF8A8275),
                              )
                            : (item.product.imageAsset.isNotEmpty
                                  ? Image.asset(
                                      item.product.imageAsset,
                                      fit: BoxFit.cover,
                                      errorBuilder:
                                          (context, error, stackTrace) =>
                                              const Icon(
                                                Icons.inventory_2_outlined,
                                                size: 20,
                                                color: Color(0xFF8A8275),
                                              ),
                                    )
                                  : const Icon(
                                      Icons.inventory_2_outlined,
                                      size: 20,
                                      color: Color(0xFF8A8275),
                                    )),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.product.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF181513),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.product.isCustom
                                ? 'Custom item'
                                : _getVariantTagline(item.product),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF756D62),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '₹${MoneyParser.formatMinorToRupees(item.product.effectivePriceMinor)}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Stepper: [ - ]  qty  [ + ]
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF7F2),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0xFFDFD6C9)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: () => _decrementCartItem(index),
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(4),
                            ),
                            child: const SizedBox(
                              width: 26,
                              height: 26,
                              child: Icon(
                                Icons.remove_rounded,
                                size: 14,
                                color: Color(0xFF474035),
                              ),
                            ),
                          ),
                          Container(
                            constraints: const BoxConstraints(minWidth: 24),
                            alignment: Alignment.center,
                            child: Text(
                              '${item.quantity}',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => _incrementCartItem(index),
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(4),
                            ),
                            child: const SizedBox(
                              width: 26,
                              height: 26,
                              child: Icon(
                                Icons.add_rounded,
                                size: 14,
                                color: Color(0xFF474035),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),

          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFE8DFD3)),
          const SizedBox(height: 14),

          // Pricing Breakdown
          _buildSummaryRow(
            label: 'Subtotal',
            value:
                '₹${_formatCurrency(_quotedSubtotal, showDecimals: _cartHasDecimals)}',
          ),
          const SizedBox(height: 8),
          // ── Discount row ─────────────────────────────────────────
          _quotedDiscount > 0
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _discountType == SalesDiscountType.percentage
                              ? 'Discount (${_formatInputValue(_discountInputValue)}%)'
                              : 'Discount',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF635A4F),
                          ),
                        ),
                      ),
                      Text(
                        '-₹${_formatCurrency(_quotedDiscount, showDecimals: _cartHasDecimals)}',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E7E34),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Edit button
                      GestureDetector(
                        onTap: _showApplyDiscountDialog,
                        child: Text(
                          'Edit',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFBA8A55),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Remove button
                      GestureDetector(
                        onTap: () {
                          _mutateCart(() {
                            _discountType = SalesDiscountType.percentage;
                            _discountInputValue = 0.0;
                          });
                          _showToast('Discount removed');
                        },
                        child: const Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: Color(0xFF8C281F),
                        ),
                      ),
                    ],
                  ),
                )
              : _buildSummaryRow(
                  label: 'Discount',
                  value: '₹0',
                  valueColor: const Color(0xFF1E7E34),
                  onTap: _showApplyDiscountDialog,
                ),
          const SizedBox(height: 8),

          // ── Note row (visible only when a note has been set) ──────
          if (_saleNote != null && _saleNote!.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  const Icon(
                    Icons.note_alt_outlined,
                    size: 13,
                    color: Color(0xFF8A8276),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _saleNote!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF635A4F),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _showAddNoteDialog,
                    child: Text(
                      'Edit',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFBA8A55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      setState(() => _saleNote = null);
                      _showToast('Note removed');
                    },
                    child: const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Color(0xFF8C281F),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Tax Row
          _buildTaxRow(),
          const SizedBox(height: 14),

          // Total Amount (Big font)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Total Amount',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              Text(
                '₹${_formatCurrency(_totalAmount, showDecimals: _cartHasDecimals)}',
                key: const Key('total_amount_value'),
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Complete Sale CTA
          ThreadStockTooltip(
            title: 'Complete Sale',
            description: _cartItems.isEmpty
                ? 'Add at least one item before completing the sale.'
                : (!_hasConcreteLocation
                      ? 'Select a store location before completing this sale.'
                      : (_quoteState == QuoteState.error
                            ? "We couldn't calculate the sale total. Please retry before completing the sale."
                            : (_quoteState == QuoteState.loading ||
                                      _quoteState == QuoteState.stale
                                  ? 'Calculating taxes… please wait a moment.'
                                  : 'Process payment and finalize customer order.'))),
            icon: Icons.check_circle_outline_rounded,
            accent:
                (_cartItems.isEmpty ||
                    !_hasConcreteLocation ||
                    _quoteState == QuoteState.error)
                ? TooltipAccent.warning
                : TooltipAccent.sales,
            disabledReason: _cartItems.isEmpty
                ? 'Add at least one item before completing the sale.'
                : (!_hasConcreteLocation
                      ? 'Select a store location before completing this sale.'
                      : (_quoteState == QuoteState.error
                            ? "We couldn't calculate the sale total. Please retry before completing the sale."
                            : (_quoteState == QuoteState.loading ||
                                      _quoteState == QuoteState.stale
                                  ? 'Calculating taxes… please wait a moment.'
                                  : null))),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap:
                    _cartItems.isEmpty ||
                        _isProcessingSale ||
                        !_hasConcreteLocation
                    ? null
                    : _completeSale,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color:
                        _cartItems.isEmpty ||
                            _isProcessingSale ||
                            !_hasConcreteLocation
                        ? const Color(0xFF7A7065)
                        : const Color(0xFF382718),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E1C1A).withOpacity(0.18),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isProcessingSale) ...[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ] else ...[
                        const Icon(
                          Icons.lock_outline_rounded,
                          size: 17,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        _isProcessingSale
                            ? 'Processing Sale...'
                            : 'Complete Sale',
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Hold Sale CTA
          ThreadStockTooltip(
            title: 'Hold Sale',
            description: _cartItems.isEmpty
                ? 'Add at least one item to hold a sale.'
                : (!_hasConcreteLocation
                      ? 'Select a store location before completing this sale.'
                      : 'Save this cart without completing payment so it can be resumed later.'),
            icon: Icons.pause_circle_outline_rounded,
            accent: (_cartItems.isEmpty || !_hasConcreteLocation)
                ? TooltipAccent.warning
                : TooltipAccent.sales,
            disabledReason: _cartItems.isEmpty
                ? 'Add at least one item to hold a sale.'
                : (!_hasConcreteLocation
                      ? 'Select a store location before completing this sale.'
                      : null),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap:
                    _cartItems.isEmpty ||
                        _isHoldingSale ||
                        _isProcessingSale ||
                        !_hasConcreteLocation
                    ? null
                    : _holdSale,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: double.infinity,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFD8CFBF)),
                  ),
                  alignment: Alignment.center,
                  child: _isHoldingSale
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF2E2720),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Holding Sale...',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF2E2720),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          'Hold Sale',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2E2720),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow({
    required String label,
    required String value,
    Color? valueColor,
    VoidCallback? onTap,
  }) {
    final row = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF635A4F),
            ),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: valueColor ?? const Color(0xFF181513),
          ),
        ),
      ],
    );

    Widget content = row;
    if (onTap != null) {
      content = InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: row,
        ),
      );
    }

    if (label.toLowerCase().contains('tax')) {
      return ThreadStockTooltip.fromKey(TooltipKey.tax, child: content);
    } else if (label.toLowerCase().contains('discount')) {
      return ThreadStockTooltip.fromKey(TooltipKey.discount, child: content);
    }
    return content;
  }

  Widget _buildTaxRow() {
    final country =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    final isIndia = country.toUpperCase() == 'IN';
    final isUnreg = _isUnregisteredGst;
    final canConfigureGst =
        AuthorizationService.instance.isOwner ||
        AuthorizationService.instance.can('settings.manage');

    String displayValue;
    Color? valueColor;
    if (_quoteState == QuoteState.loading || _quoteState == QuoteState.stale) {
      displayValue = 'Calculating…';
      valueColor = const Color(0xFF8A8175);
    } else if (_quoteState == QuoteState.error) {
      displayValue = 'Unavailable';
      valueColor = const Color(0xFFB3261E);
    } else if (isUnreg) {
      displayValue = 'Not applicable';
      valueColor = const Color(0xFF6E665B);
    } else {
      displayValue =
          '₹${_formatCurrency(_taxAmount, showDecimals: _cartHasDecimals)}';
      valueColor = const Color(0xFF181513);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _taxLabel,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF635A4F),
                ),
              ),
              if (isIndia && isUnreg && _quoteState == QuoteState.valid) ...[
                const SizedBox(width: 5),
                ThreadStockTooltip(
                  title: 'GST Compliance',
                  description:
                      'GST is not being charged because this business is not currently marked as GST registered.',
                  icon: Icons.info_outline_rounded,
                  accent: TooltipAccent.neutral,
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.help,
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: Color(0xFF8A8175),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                displayValue,
                key: const Key('tax_amount_value'),
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                  fontStyle:
                      (_quoteState == QuoteState.loading ||
                          _quoteState == QuoteState.stale)
                      ? FontStyle.italic
                      : FontStyle.normal,
                ),
              ),
            ],
          ),
          if (isIndia &&
              isUnreg &&
              _quoteState == QuoteState.valid &&
              canConfigureGst) ...[
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                key: const Key('configure_gst_button'),
                onTap: () {
                  if (widget.onConfigureGst != null) {
                    widget.onConfigureGst!();
                  } else {
                    _showToast(
                      'Navigate to Settings > Business Profile to configure GST.',
                    );
                  }
                },
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  child: Text(
                    'Configure GST',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFBA8A55),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (_quoteState == QuoteState.error) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    "We couldn't calculate the sale total. Please retry before completing the sale.",
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFFB3261E),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _triggerTaxQuote(immediate: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      'Retry',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFBA8A55),
                        decoration: TextDecoration.underline,
                      ),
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

  String _getVariantTagline(PosProduct product) {
    if (product.isCustom) {
      return 'Custom item';
    }
    // Extracts clean variant text, e.g. "Black • M"
    final parts = product.variantSubtitle.split(' • SKU:');
    if (parts.isNotEmpty) {
      return parts[0];
    }
    return product.variantSubtitle;
  }

  String _formatInputValue(double val) {
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    final str = val.toStringAsFixed(2);
    return str.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  String _formatCurrency(num amount, {bool showDecimals = false}) {
    // Safe minor currency representation (paise)
    final paise = (amount * 100).round();
    final isNegative = paise < 0;
    final absPaise = paise.abs();
    final intPart = absPaise ~/ 100;
    final decPart = absPaise % 100;

    final str = intPart.toString();
    String formattedInt;
    if (str.length <= 3) {
      formattedInt = str;
    } else {
      final lastThree = str.substring(str.length - 3);
      final rest = str.substring(0, str.length - 3);

      final buffer = StringBuffer();
      for (int i = 0; i < rest.length; i++) {
        if (i > 0 && (rest.length - i) % 2 == 0) {
          buffer.write(',');
        }
        buffer.write(rest[i]);
      }
      formattedInt = '${buffer.toString()},$lastThree';
    }

    final sign = isNegative ? '-' : '';
    if (decPart > 0 || showDecimals) {
      return '$sign$formattedInt.${decPart.toString().padLeft(2, '0')}';
    }
    return '$sign$formattedInt';
  }

  // ========================================================
  // 7. POS CHECKOUT & MODALS
  // ========================================================
  void _completeSale() {
    if (!_hasConcreteLocation) {
      _showToast(
        'Select a store location before completing this sale.',
        isError: true,
      );
      return;
    }
    if (_cartItems.isEmpty) {
      _showToast('Cart is empty. Add products before completing a sale.');
      return;
    }
    if (_isProcessingSale) return;

    // Block completion if the server-authoritative tax quote is not yet confirmed.
    // The server will reject any total that doesn't match its own calculation.
    if (_quoteState == QuoteState.loading || _quoteState == QuoteState.stale) {
      _showToast(
        'Calculating taxes… please wait a moment before completing.',
        isError: true,
      );
      return;
    }
    if (!_hasValidQuote) {
      _showToast(
        _quoteErrorMessage ??
            "We couldn't calculate the sale total. Please retry before completing the sale.",
        isError: true,
      );
      _triggerTaxQuote(immediate: true);
      return;
    }

    // Check stock upfront before opening payment
    for (final item in _cartItems) {
      if (item.quantity > item.product.stockCount) {
        _showToast(
          '${item.product.title} only has ${item.product.stockCount} units available. Reduce the quantity before completing this sale.',
        );
        return;
      }
    }

    _showPaymentSelectionDialog();
  }

  void _showPaymentSelectionDialog() {
    final paymentQuoteRevision = _quoteRevision;
    String selectedMethod = 'cash'; // 'cash', 'card', 'upi', 'split'
    final refCtrl = TextEditingController();
    String? paymentError;

    showDialog(
      context: context,
      barrierDismissible: !_isProcessingSale,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final isSplitConfigured =
              _paymentState.mode == PaymentMode.split &&
              _paymentState.isConfirmed;
          final currentTotalMinor = _totalAmountMinor;
          final isStale =
              isSplitConfigured && _paymentState.isStale(currentTotalMinor);
          final allocatedMinor = isSplitConfigured
              ? _paymentState.totalAllocatedMinor
              : currentTotalMinor;
          final remainingMinor = currentTotalMinor - allocatedMinor;
          final remainingAmount = (remainingMinor.abs()) / 100;

          return AlertDialog(
            backgroundColor: const Color(0xFFFAF7F2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF0E4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.payments_outlined,
                    color: Color(0xFFBA8A55),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Complete Sale — Payment',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Order Summary Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFDFD4C5)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Items (${_cartItems.length}):',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: const Color(0xFF6B6358),
                                ),
                              ),
                              Text(
                                '₹${_formatCurrency(_quotedSubtotal, showDecimals: _cartHasDecimals)}',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (_quotedDiscount > 0) ...[
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _discountType == SalesDiscountType.percentage
                                      ? 'Discount (${_formatInputValue(_discountInputValue)}%):'
                                      : 'Discount:',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    color: const Color(0xFF1E7E34),
                                  ),
                                ),
                                Text(
                                  '-₹${_formatCurrency(_quotedDiscount, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E7E34),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          const Divider(height: 1, color: Color(0xFFDFD4C5)),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Payable',
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              Text(
                                '₹${_formatCurrency(_totalAmount, showDecimals: _cartHasDecimals)}',
                                style: GoogleFonts.inter(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ),
                          if (_selectedCustomer != null) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(
                                  Icons.person_outline,
                                  size: 14,
                                  color: Color(0xFF8C8275),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _selectedCustomer!,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFF6B6358),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (isSplitConfigured) ...[
                      // Confirmed Split Breakdown (Reused directly, no need to click Split again)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isStale
                                ? const Color(0xFFE07A5F)
                                : const Color(0xFFDFD4C5),
                            width: isStale ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      isStale
                                          ? Icons.warning_amber_rounded
                                          : Icons.call_split_rounded,
                                      size: 16,
                                      color: isStale
                                          ? const Color(0xFFC84C0C)
                                          : const Color(0xFFBA8A55),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Split Payment',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: isStale
                                            ? const Color(0xFFC84C0C)
                                            : const Color(0xFF181513),
                                      ),
                                    ),
                                  ],
                                ),
                                if (isStale)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF4E5),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFE07A5F),
                                      ),
                                    ),
                                    child: Text(
                                      'Needs Update',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFFC84C0C),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Divider(height: 1, color: Color(0xFFDFD4C5)),
                            const SizedBox(height: 8),

                            // Allocations breakdown
                            ..._paymentState.allocations.map((alloc) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      alloc.displayName,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF181513),
                                      ),
                                    ),
                                    Text(
                                      '₹${_formatCurrency(alloc.amount, showDecimals: _cartHasDecimals)}',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF181513),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),

                            const SizedBox(height: 8),
                            const Divider(height: 1, color: Color(0xFFDFD4C5)),
                            const SizedBox(height: 8),

                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isStale
                                      ? 'Previous Allocation'
                                      : 'Total Allocated',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF6B6358),
                                  ),
                                ),
                                Text(
                                  '₹${_formatCurrency(_paymentState.totalAllocated, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Remaining',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isStale
                                        ? const Color(0xFFC84C0C)
                                        : const Color(0xFF6B6358),
                                  ),
                                ),
                                Text(
                                  '₹${_formatCurrency(remainingAmount, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isStale
                                        ? const Color(0xFFC84C0C)
                                        : const Color(0xFF1E7E34),
                                  ),
                                ),
                              ],
                            ),

                            if (isStale) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Total Payable changed. Please update payment allocations before completing.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFFC84C0C),
                                ),
                              ),
                            ],

                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFBA8A55),
                                    side: const BorderSide(
                                      color: Color(0xFFBA8A55),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 14,
                                  ),
                                  label: const Text('Edit Split'),
                                  onPressed: () {
                                    _showSplitPaymentDialog(
                                      onConfirmed: () {
                                        setModalState(() {});
                                      },
                                    );
                                  },
                                ),
                                TextButton(
                                  onPressed: () {
                                    setModalState(() {
                                      _paymentState = const CartPaymentState();
                                      selectedMethod = 'cash';
                                      _persistActiveSession();
                                    });
                                  },
                                  child: Text(
                                    'Switch to Single Payment',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      color: const Color(0xFF8C8275),
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      // Normal Payment-Method Selection: Cash, Card, UPI, Split
                      Text(
                        'Select Payment Method',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B6358),
                        ),
                      ),
                      const SizedBox(height: 8),

                      Row(
                        children: [
                          _buildPaymentMethodOption(
                            label: 'Cash',
                            icon: Icons.payments_outlined,
                            isSelected: selectedMethod == 'cash',
                            onTap: () => setModalState(() {
                              selectedMethod = 'cash';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'Card',
                            icon: Icons.credit_card_rounded,
                            isSelected: selectedMethod == 'card',
                            onTap: () => setModalState(() {
                              selectedMethod = 'card';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'UPI',
                            icon: Icons.qr_code_rounded,
                            isSelected: selectedMethod == 'upi',
                            onTap: () => setModalState(() {
                              selectedMethod = 'upi';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'Split',
                            icon: Icons.call_split_rounded,
                            isSelected: false,
                            onTap: () {
                              _showSplitPaymentDialog(
                                onConfirmed: () {
                                  setModalState(() {});
                                },
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (selectedMethod == 'card') ...[
                        TextField(
                          controller: refCtrl,
                          decoration: InputDecoration(
                            labelText:
                                'Card Reference / Last 4 Digits (Optional)',
                            hintText: 'e.g. 4242 or AUTH123',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ] else if (selectedMethod == 'upi') ...[
                        TextField(
                          controller: refCtrl,
                          decoration: InputDecoration(
                            labelText: 'UPI Transaction Reference (Optional)',
                            hintText: 'e.g. UPI Ref / GooglePay / PhonePe ID',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ],
                    ],

                    if (paymentError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        paymentError!,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB3261E),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: _isProcessingSale ? null : () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: const Color(0xFF6B6358)),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  disabledBackgroundColor: const Color(0xFF7A7065),
                ),
                onPressed: (_isProcessingSale || (isSplitConfigured && isStale))
                    ? null
                    : () async {
                        await _processConfirmedSale(
                          dialogContext: ctx,
                          paymentQuoteRevision: paymentQuoteRevision,
                          selectedMethod: isSplitConfigured
                              ? 'split'
                              : selectedMethod,
                          referenceNumber: refCtrl.text.trim(),
                          setModalError: (err) =>
                              setModalState(() => paymentError = err),
                        );
                      },
                child: _isProcessingSale
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        'Confirm & Complete ₹${_formatCurrency(_totalAmount, showDecimals: _cartHasDecimals)}',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPaymentMethodOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF1E1C1A) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFFDFD4C5),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected
                    ? const Color(0xFFFAF0E4)
                    : const Color(0xFF6B6358),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _processConfirmedSale({
    required BuildContext dialogContext,
    required String selectedMethod,
    String? referenceNumber,
    required void Function(String?) setModalError,
    required int paymentQuoteRevision,
  }) async {
    if (_isProcessingSale) return;
    if (!_hasValidQuote || paymentQuoteRevision != _quoteRevision) {
      setModalError(
        'The tax quote changed. Close payment and review the updated total before completing.',
      );
      return;
    }
    final quote = _currentQuote!;
    // 1. Double check quantities against live stock
    for (final item in _cartItems) {
      if (item.product.isCustom) continue;
      if (item.quantity > item.product.stockCount) {
        setModalError(
          '${item.product.title} only has ${item.product.stockCount} units available. Reduce the quantity before completing this sale.',
        );
        return;
      }
    }

    // 2. Prepare payments payload
    final List<Map<String, dynamic>> paymentsPayload = [];
    final currentTotalMinor = _totalAmountMinor;

    if (selectedMethod == 'split') {
      if (!_paymentState.isConfirmed || _paymentState.allocations.isEmpty) {
        setModalError(
          'Please configure and confirm split payment allocations.',
        );
        return;
      }
      if (_paymentState.isStale(currentTotalMinor)) {
        setModalError(
          'Payment allocations do not match the current cart total. Please edit split.',
        );
        return;
      }
      if (_paymentState.totalAllocatedMinor != currentTotalMinor) {
        setModalError('Allocated amount does not match total payable.');
        return;
      }

      for (final alloc in _paymentState.allocations) {
        paymentsPayload.add({
          'payment_method': alloc.method,
          'amount_minor': alloc.amountMinor,
          'processing_type': 'recorded',
          if (alloc.reference != null && alloc.reference!.isNotEmpty)
            'reference_number': alloc.reference,
          'currency_code': _currentQuote!.currencyCode,
        });
      }
    } else {
      paymentsPayload.add({
        'payment_method': selectedMethod,
        'amount_minor': currentTotalMinor,
        'processing_type': 'recorded',
        if (referenceNumber != null && referenceNumber.isNotEmpty)
          'reference_number': referenceNumber,
        'currency_code': _currentQuote!.currencyCode,
      });
    }

    setState(() {
      _isProcessingSale = true;
    });

    final businessId =
        CurrentBusinessService.instance.currentBusinessId ?? 'default_business';
    final itemsPayload = quote.lines.map((line) => line.toJson()).toList();

    final operationId = ActiveSaleSession.instance.operationId ??
        PendingSaleOperationStore.generateOperationId();
    ActiveSaleSession.instance.operationId = operationId;

    try {
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: operationId,
        businessId: businessId,
        userId: AuthService.instance.currentUser?.id,
        locationId: _locationId,
        saleId: _resumedSaleId,
        customerId: _selectedCustomerId,
        customerName: _selectedCustomer,
        subtotalMinor: quote.subtotalMinor,
        discountMinor: quote.discountMinor,
        taxMinor: quote.taxMinor,
        totalMinor: quote.totalMinor,
        items: itemsPayload,
        payments: paymentsPayload,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessingSale = false;
        });
        setModalError(
          'Failed to record pending checkout operation to durable disk storage: $e. Unsafe to proceed without transaction identity.',
        );
      }
      return;
    }

    try {
      final result = await _salesRepository.completeSale(
        businessId: businessId,
        locationId: _locationId,
        saleId: _resumedSaleId,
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
        note: _saleNote,
        idempotencyKey: operationId,
        items: itemsPayload,
        payments: paymentsPayload,
      );

      if (!mounted) return;

      if (result.success && result.sale != null) {
        final completedSale = result.sale!;

        await PendingSaleOperationStore.instance.markSaleResolved(
          operationId,
          serverSaleId: completedSale.id,
          serverSaleNumber: completedSale.saleNumber,
        );
        ActiveSaleSession.instance.operationId = null;

        // Broadcast inventory & reporting changes
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        if (businessId.isNotEmpty) {
          ReportingRefreshCoordinator.instance.notifySalesDataChanged(
            businessId: businessId,
            locationId: _locationId,
          );
        }

        // 1. Authoritative invoice loading from persisted completed sale
        final invoiceData = await SalesRepository.instance.loadInvoiceData(
          businessId: businessId,
          saleId: completedSale.id,
          preloadedSale: completedSale,
        );

        // 2. Decrement local catalog count immediately so UI reflects stock update
        for (final item in _cartItems) {
          if (item.product.isCustom) continue;
          final catIdx = _catalog.indexWhere((p) => p.id == item.product.id);
          if (catIdx >= 0) {
            final old = _catalog[catIdx];
            final newCount = (old.stockCount - item.quantity).clamp(0, 999999);
            _catalog[catIdx] = old.copyWith(stockCount: newCount);
          }
        }

        if (dialogContext.mounted) {
          Navigator.pop(dialogContext); // Close payment dialog
        }

        // 3. Clear active sale state AFTER persisted sale data is loaded
        setState(() {
          _clearActiveSaleState(preserveLocation: true);
          _isProcessingSale = false;
        });

        // Trigger background refresh of products/inventory
        _loadProducts();

        // 4. Show polished Sale Complete modal
        if (invoiceData != null && mounted) {
          SaleCompleteModal.show(
            context: context,
            invoice: invoiceData,
            onStartNewSale: () {
              setState(() {
                _clearActiveSaleState(preserveLocation: true);
              });
            },
          );
        } else if (mounted) {
          _showSaleReceiptDialog(completedSale);
        }
      } else {
        setState(() {
          _isProcessingSale = false;
        });
        final msg = result.errorMessage ?? 'Failed to complete sale';
        final isDefinitive = msg.contains('available') ||
            msg.contains('authorized') ||
            msg.contains('mismatch') ||
            msg.contains('location') ||
            msg.contains('exceeds');
        if (isDefinitive) {
          await PendingSaleOperationStore.instance.markSaleRejected(
            operationId,
            msg,
          );
          ActiveSaleSession.instance.operationId = null;
        } else {
          await PendingSaleOperationStore.instance.markSaleUncertain(
            operationId,
            msg,
          );
        }
        setModalError(msg);
      }
    } catch (e) {
      final msg = e.toString();
      final isDefinitive = e is PostgrestException &&
          (e.code == 'P0001' || e.code == '42501' || e.code == '23503');
      if (isDefinitive) {
        await PendingSaleOperationStore.instance.markSaleRejected(
          operationId,
          msg,
        );
        ActiveSaleSession.instance.operationId = null;
      } else {
        await PendingSaleOperationStore.instance.markSaleUncertain(
          operationId,
          msg,
        );
      }
      if (mounted) {
        setState(() {
          _isProcessingSale = false;
        });
        setModalError(msg);
      }
    }
  }

  void _showSaleReceiptDialog(Sale sale) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFDFD4C5)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF2E7D32),
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sale Completed',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  Text(
                    'Receipt #${sale.saleNumber}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2D6C5)),
                ),
                child: Column(
                  children: [
                    _buildReceiptRow('Sale Number', sale.saleNumber),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Customer',
                      sale.customerName ??
                          (sale.customerId == null
                              ? 'Walk-in Customer'
                              : 'Attached Customer'),
                    ),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Payment',
                      sale.payments.isNotEmpty
                          ? '${sale.payments.first.paymentMethod.toUpperCase()} • ₹${_formatCurrency(sale.total, showDecimals: sale.total % 1 != 0)}'
                          : 'Recorded',
                    ),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Date & Time',
                      '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year} ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}',
                    ),
                    const Divider(height: 18, color: Color(0xFFDFD4C5)),
                    _buildReceiptRow(
                      'Subtotal',
                      '₹${_formatCurrency(sale.subtotal, showDecimals: sale.subtotal % 1 != 0 || sale.discount % 1 != 0)}',
                    ),
                    if (sale.discount > 0) ...[
                      const SizedBox(height: 6),
                      _buildReceiptRow(
                        'Discount',
                        '-₹${_formatCurrency(sale.discount, showDecimals: sale.discount % 1 != 0)}',
                        color: const Color(0xFF1E7E34),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Tax',
                      '₹${_formatCurrency(sale.tax, showDecimals: sale.tax % 1 != 0)}',
                    ),
                    const Divider(height: 18, color: Color(0xFFDFD4C5)),
                    _buildReceiptRow(
                      'Total Paid',
                      '₹${_formatCurrency(sale.total, showDecimals: sale.total % 1 != 0)}',
                      isBold: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFDFD4C5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              final businessId =
                  CurrentBusinessService.instance.currentBusinessId ??
                      sale.businessId;
              final inv = await SalesRepository.instance.loadInvoiceData(
                businessId: businessId,
                saleId: sale.id,
                preloadedSale: sale,
              );
              if (inv != null && ctx.mounted) {
                FullInvoicePreviewDialog.show(context: ctx, invoice: inv);
              } else if (ctx.mounted) {
                _showToast(
                  'Invoice preview not available for ${sale.saleNumber}',
                );
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.print_outlined,
                  size: 16,
                  color: Color(0xFF2E2720),
                ),
                const SizedBox(width: 6),
                Text(
                  'Print / View Invoice',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF2E2720),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              Navigator.pop(ctx);
            },
            child: Text(
              'New Sale',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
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

  Future<void> _holdSale() async {
    if (!_hasConcreteLocation) {
      _showToast(
        'Select a store location before completing this sale.',
        isError: true,
      );
      return;
    }
    if (_cartItems.isEmpty || _isHoldingSale || _isProcessingSale) return;
    setState(() => _isHoldingSale = true);

    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (businessId == null ||
        businessId.isEmpty ||
        businessId.startsWith('biz_')) {
      if (mounted) setState(() => _isHoldingSale = false);
      _showToast('Select a business before holding this sale.', isError: true);
      return;
    }

    final result = await SalesRepository.instance.holdSale(
      businessId: businessId,
      locationId: _locationId,
      customerId: _selectedCustomerId,
      customerName: _selectedCustomer,
      customerPhone: _customerPhone,
      saleId: _resumedSaleId,
      subtotal: _subtotal,
      discount: _calculatedDiscountAmount,
      discountType: _discountType == SalesDiscountType.percentage
          ? 'percentage'
          : 'flat',
      discountRate: _discountInputValue,
      tax: _taxAmount,
      total: _totalAmount,
      currencyCode:
          CurrentBusinessService.instance.currentBusiness?.currencyCode ??
          'INR',
      note: _saleNote,
      items: _buildItemsPayload(),
    );

    if (!mounted) return;
    if (!result.success) {
      setState(() => _isHoldingSale = false);
      _showToast(
        result.errorMessage ?? 'Could not hold this sale.',
        isError: true,
      );
      return;
    }

    setState(() {
      _clearActiveSaleState();
      _isHoldingSale = false;
    });
    _showToast(
      'Sale held successfully',
      detail: 'Resume it anytime from Sales → Held Sales.',
    );
  }

  void _showSelectCustomerDialog() {
    final searchCtrl = TextEditingController();
    final newNameCtrl = TextEditingController();
    final newPhoneCtrl = TextEditingController();
    final newEmailCtrl = TextEditingController();

    final searchFocusNode = FocusNode();
    final nameFocusNode = FocusNode();
    final phoneFocusNode = FocusNode();
    final emailFocusNode = FocusNode();

    // Default country/ISD from current business settings
    final bizCountryCode =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    final defaultIsd = CustomerInputClassifier.defaultIsdForCountryCode(
      bizCountryCode,
    );
    String selectedIsd = defaultIsd;

    List<Customer> recentCustomers = [];
    bool isLoadingRecent = true;
    List<Customer> searchResults = [];
    bool isSearching = false;
    bool showCreateForm = false;
    String? formError;
    Customer? duplicateCustomer;
    bool isCreating = false;

    // Track user manual edits to ensure we NEVER overwrite manual user input
    bool isNameManuallyEdited = false;
    bool isPhoneManuallyEdited = false;
    bool isEmailManuallyEdited = false;

    Timer? debounceTimer;
    bool hasLoadedInitial = false;

    final businessId = CurrentBusinessService.instance.currentBusinessId ?? '';

    void Function()? listenerCleanup;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> loadRecentCustomers() async {
            if (!ctx.mounted) return;
            setModalState(() => isLoadingRecent = true);
            try {
              String resolvedBizId = businessId;
              if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
                final res = await SalesRepository.instance
                    .resolveCurrentBusinessId();
                if (res != null && res.isNotEmpty) resolvedBizId = res;
              }
              final list = await SalesRepository.instance.getRecentCustomers(
                businessId: resolvedBizId,
                limit: 10,
              );
              if (ctx.mounted) {
                setModalState(() {
                  recentCustomers = list;
                  isLoadingRecent = false;
                });
              }
            } catch (e) {
              if (ctx.mounted) {
                setModalState(() {
                  isLoadingRecent = false;
                });
              }
            }
          }

          if (!hasLoadedInitial) {
            hasLoadedInitial = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              loadRecentCustomers();
            });

            void onCustomerChanged() {
              if (ctx.mounted) {
                loadRecentCustomers();
              }
            }

            CustomerChangeNotifier.instance.addListener(onCustomerChanged);
            listenerCleanup = () {
              CustomerChangeNotifier.instance.removeListener(onCustomerChanged);
            };
          }

          void autoFillFromSearch(String rawQuery) {
            final classification = CustomerInputClassifier.classify(
              rawQuery,
              defaultIsd: defaultIsd,
            );

            switch (classification.type) {
              case CustomerInputType.phone:
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = classification.detectedPhone ?? '';
                  if (classification.detectedIsd != null) {
                    selectedIsd = classification.detectedIsd!;
                  }
                }
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = '';
                }
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = '';
                }
                break;

              case CustomerInputType.email:
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = classification.detectedEmail ?? '';
                }
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = '';
                }
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = '';
                }
                break;

              case CustomerInputType.name:
                if (!isNameManuallyEdited) {
                  newNameCtrl.text = classification.detectedName ?? '';
                }
                if (!isPhoneManuallyEdited) {
                  newPhoneCtrl.text = '';
                }
                if (!isEmailManuallyEdited) {
                  newEmailCtrl.text = '';
                }
                break;

              case CustomerInputType.empty:
                if (!isNameManuallyEdited) newNameCtrl.text = '';
                if (!isPhoneManuallyEdited) newPhoneCtrl.text = '';
                if (!isEmailManuallyEdited) newEmailCtrl.text = '';
                break;
            }
          }

          Future<void> doSearch(String query) async {
            if (query.isEmpty) {
              setModalState(() {
                searchResults = [];
                isSearching = false;
              });
              return;
            }
            setModalState(() => isSearching = true);
            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }
            final results = await SalesRepository.instance.searchCustomers(
              businessId: resolvedBizId,
              query: query,
              defaultIsd: defaultIsd,
            );
            if (ctx.mounted) {
              setModalState(() {
                searchResults = results;
                isSearching = false;
              });
            }
          }

          Future<void> doCreate() async {
            final name = newNameCtrl.text.trim();
            final localPhone = newPhoneCtrl.text.trim();
            final email = newEmailCtrl.text.trim();

            if (name.isEmpty) {
              setModalState(() => formError = 'Full Name is required');
              nameFocusNode.requestFocus();
              return;
            }

            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }

            String? phoneE164;
            if (localPhone.isNotEmpty) {
              phoneE164 = CustomerInputClassifier.normalizeToE164(
                localPhone,
                defaultIsd: selectedIsd,
              );
            }

            // Real-time duplicate check
            final duplicate = await SalesRepository.instance
                .findDuplicateCustomer(
                  businessId: resolvedBizId,
                  phoneE164: phoneE164,
                  email: email.isNotEmpty ? email : null,
                );

            if (duplicate != null) {
              if (ctx.mounted) {
                setModalState(() {
                  duplicateCustomer = duplicate;
                  formError = 'Customer already exists';
                });
              }
              return;
            }

            setModalState(() {
              isCreating = true;
              formError = null;
              duplicateCustomer = null;
            });

            final created = await SalesRepository.instance.createCustomer(
              businessId: resolvedBizId,
              name: name,
              phone: phoneE164,
              email: email.isNotEmpty ? email : null,
            );

            if (!ctx.mounted) return;

            if (created != null) {
              setState(() {
                _selectedCustomer = created.name;
                _selectedCustomerId = created.id;
                _customerPhone = created.phone;
              });
              _persistActiveSession();
              Navigator.pop(ctx);
              _showToast('Customer "${created.name}" attached to sale');
            } else {
              setModalState(() {
                isCreating = false;
                formError = 'Failed to create customer. Check your connection.';
              });
            }
          }

          Future<void> handleSearchSubmitted(String query) async {
            final q = query.trim();
            if (q.isEmpty) return; // Do not attach Walk-in on empty Enter
            debounceTimer?.cancel();

            String resolvedBizId = businessId;
            if (resolvedBizId.isEmpty || resolvedBizId.startsWith('biz_')) {
              final res = await SalesRepository.instance
                  .resolveCurrentBusinessId();
              if (res != null && res.isNotEmpty) resolvedBizId = res;
            }

            List<Customer> candidates = searchResults;
            if (candidates.isEmpty || isSearching) {
              setModalState(() => isSearching = true);
              candidates = await SalesRepository.instance.searchCustomers(
                businessId: resolvedBizId,
                query: q,
                defaultIsd: defaultIsd,
              );
              if (ctx.mounted) {
                setModalState(() {
                  searchResults = candidates;
                  isSearching = false;
                });
              }
            }

            final classification = CustomerInputClassifier.classify(
              q,
              defaultIsd: defaultIsd,
            );
            Customer? exactMatch;

            if (classification.type == CustomerInputType.phone) {
              final cleanQ = CustomerInputClassifier.cleanDigits(q);
              final e164Q = classification.normalizedE164;
              for (final c in candidates) {
                if (c.phone == null || c.phone!.isEmpty) continue;
                final cClean = CustomerInputClassifier.cleanDigits(c.phone!);
                final cE164 = CustomerInputClassifier.normalizeToE164(
                  c.phone!,
                  defaultIsd: defaultIsd,
                );
                if (c.phone == q ||
                    (e164Q.isNotEmpty &&
                        (c.phone == e164Q || cE164 == e164Q)) ||
                    (cleanQ.length >= 7 &&
                        (cClean == cleanQ ||
                            cClean.endsWith(cleanQ) ||
                            cleanQ.endsWith(cClean)))) {
                  exactMatch = c;
                  break;
                }
              }
              if (exactMatch == null) {
                final dup = await SalesRepository.instance
                    .findDuplicateCustomer(
                      businessId: resolvedBizId,
                      phoneE164: e164Q.isNotEmpty ? e164Q : null,
                    );
                if (dup != null) exactMatch = dup;
              }
            } else if (classification.type == CustomerInputType.email ||
                q.contains('@')) {
              final emailLower = q.toLowerCase();
              for (final c in candidates) {
                if (c.email != null &&
                    c.email!.trim().toLowerCase() == emailLower) {
                  exactMatch = c;
                  break;
                }
              }
              if (exactMatch == null) {
                final dup = await SalesRepository.instance
                    .findDuplicateCustomer(
                      businessId: resolvedBizId,
                      email: emailLower,
                    );
                if (dup != null) exactMatch = dup;
              }
            } else {
              // Name match
              final nameLower = q.toLowerCase();
              for (final c in candidates) {
                if (c.name.trim().toLowerCase() == nameLower) {
                  exactMatch = c;
                  break;
                }
              }
            }

            // 1. If exact/strong matching customer exists:
            //    -> attach/select that customer
            if (exactMatch != null && ctx.mounted) {
              final match = exactMatch;
              setState(() {
                _selectedCustomer = match.name;
                _selectedCustomerId = match.id;
                _customerPhone = match.phone;
              });
              _persistActiveSession();
              Navigator.pop(ctx);
              _showToast('${match.name} attached to sale');
              return;
            }

            // 2. If no matching customer exists:
            //    -> automatically expand Create new customer
            //    -> infer what type of value was entered
            //    -> put it into the correct field
            //    -> focus the next missing required field
            if (ctx.mounted) {
              setModalState(() {
                showCreateForm = true;
                formError = null;
                duplicateCustomer = null;
                isNameManuallyEdited = false;
                isPhoneManuallyEdited = false;
                isEmailManuallyEdited = false;
                autoFillFromSearch(q);
              });

              final targetFocus = classification.type == CustomerInputType.name
                  ? phoneFocusNode
                  : nameFocusNode;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) {
                  targetFocus.requestFocus();
                }
              });
            }
          }

          final hasExactMatch = searchResults.any((c) {
            final cleanSearch = CustomerInputClassifier.cleanDigits(
              searchCtrl.text,
            );
            final isEmail = searchCtrl.text.contains('@');
            if (isEmail && c.email != null) {
              return c.email!.toLowerCase() ==
                  searchCtrl.text.trim().toLowerCase();
            }
            if (cleanSearch.length >= 7 && c.phone != null) {
              return CustomerInputClassifier.cleanDigits(c.phone!) ==
                  cleanSearch;
            }
            return false;
          });

          return Focus(
            autofocus: false,
            onKeyEvent: (node, event) {
              if (event.logicalKey == LogicalKeyboardKey.alt ||
                  event.logicalKey == LogicalKeyboardKey.altLeft ||
                  event.logicalKey == LogicalKeyboardKey.altRight ||
                  event.logicalKey == LogicalKeyboardKey.control ||
                  event.logicalKey == LogicalKeyboardKey.controlLeft ||
                  event.logicalKey == LogicalKeyboardKey.controlRight ||
                  event.logicalKey == LogicalKeyboardKey.shift ||
                  event.logicalKey == LogicalKeyboardKey.shiftLeft ||
                  event.logicalKey == LogicalKeyboardKey.shiftRight ||
                  event.logicalKey == LogicalKeyboardKey.meta ||
                  event.logicalKey == LogicalKeyboardKey.metaLeft ||
                  event.logicalKey == LogicalKeyboardKey.metaRight) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                if (showCreateForm) {
                  setModalState(() {
                    showCreateForm = false;
                    formError = null;
                    duplicateCustomer = null;
                  });
                  searchFocusNode.requestFocus();
                  return KeyEventResult.handled;
                } else {
                  Navigator.pop(ctx);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: const Color(0xFFFAF7F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFDFD4C5)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 460,
                  maxHeight: 680,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title
                      Text(
                        'Attach Customer',
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Search field
                      TextField(
                        key: const Key('customer_search_field'),
                        controller: searchCtrl,
                        focusNode: searchFocusNode,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Search by name, phone or email...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                          ),
                          suffixIcon: isSearching
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                    ),
                                  ),
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFDFD4C5),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFDFD4C5),
                            ),
                          ),
                        ),
                        onChanged: (v) {
                          if (showCreateForm) {
                            autoFillFromSearch(v);
                          }
                          debounceTimer?.cancel();
                          debounceTimer = Timer(
                            const Duration(milliseconds: 200),
                            () {
                              doSearch(v.trim());
                            },
                          );
                          setModalState(() {});
                        },
                        onSubmitted: (query) {
                          handleSearchSubmitted(query);
                        },
                      ),
                      const SizedBox(height: 10),

                      // Results list
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            // Walk-in option (always visible)
                            _buildCustomerSearchTile(
                              key: const Key('walk_in_customer_tile'),
                              name: 'Walk-in Customer',
                              subtitle: 'No account attached',
                              isAttached:
                                  _selectedCustomerId == null &&
                                  (_selectedCustomer == null ||
                                      _selectedCustomer == 'Walk-in Customer'),
                              onTap: () {
                                setState(() {
                                  _selectedCustomer = 'Walk-in Customer';
                                  _selectedCustomerId = null;
                                  _customerPhone = null;
                                });
                                _persistActiveSession();
                                Navigator.pop(ctx);
                                _showToast('Walk-in sale');
                              },
                            ),

                            // Search is empty: display Recent Customers
                            if (searchCtrl.text.trim().isEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 12,
                                  top: 12,
                                  bottom: 6,
                                ),
                                child: Text(
                                  'Recent Customers',
                                  key: const Key('recent_customers_header'),
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF7A7268),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                              if (isLoadingRecent)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                )
                              else if (recentCustomers.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    'No saved customers found.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: const Color(0xFF8A8276),
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                )
                              else
                                for (final c in recentCustomers)
                                  _buildCustomerSearchTile(
                                    key: Key('customer_tile_${c.id}'),
                                    name: c.name,
                                    subtitle:
                                        c.phone != null && c.phone!.isNotEmpty
                                        ? (c.email != null &&
                                                  c.email!.isNotEmpty
                                              ? '${c.phone} • ${c.email}'
                                              : c.phone!)
                                        : (c.email ?? ''),
                                    isAttached: c.id == _selectedCustomerId,
                                    onTap: () {
                                      setState(() {
                                        _selectedCustomer = c.name;
                                        _selectedCustomerId = c.id;
                                        _customerPhone = c.phone;
                                      });
                                      _persistActiveSession();
                                      Navigator.pop(ctx);
                                      _showToast('${c.name} attached to sale');
                                    },
                                  ),

                              // Option to create new customer even when search is empty
                              InkWell(
                                key: const Key('create_new_customer_tile'),
                                onTap: () {
                                  setModalState(() {
                                    showCreateForm = !showCreateForm;
                                    if (showCreateForm) {
                                      autoFillFromSearch(searchCtrl.text);
                                    }
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.person_add_alt_1_outlined,
                                        size: 16,
                                        color: Color(0xFFBA8A55),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Create new customer',
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFFBA8A55),
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        showCreateForm
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: const Color(0xFFBA8A55),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ] else ...[
                              // Search is active
                              if (isSearching)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                )
                              else if (searchResults.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    'No customers matching "${searchCtrl.text.trim()}".',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF8A8276),
                                    ),
                                  ),
                                )
                              else
                                for (final c in searchResults)
                                  _buildCustomerSearchTile(
                                    key: Key('customer_tile_${c.id}'),
                                    name: c.name,
                                    subtitle:
                                        c.phone != null && c.phone!.isNotEmpty
                                        ? (c.email != null &&
                                                  c.email!.isNotEmpty
                                              ? '${c.phone} • ${c.email}'
                                              : c.phone!)
                                        : (c.email ?? ''),
                                    isAttached: c.id == _selectedCustomerId,
                                    onTap: () {
                                      setState(() {
                                        _selectedCustomer = c.name;
                                        _selectedCustomerId = c.id;
                                        _customerPhone = c.phone;
                                      });
                                      _persistActiveSession();
                                      Navigator.pop(ctx);
                                      _showToast('${c.name} attached to sale');
                                    },
                                  ),

                              // "Create new customer" option when not exact match
                              if (!isSearching && !hasExactMatch)
                                InkWell(
                                  key: const Key('create_new_customer_tile'),
                                  onTap: () {
                                    setModalState(() {
                                      showCreateForm = !showCreateForm;
                                      if (showCreateForm) {
                                        autoFillFromSearch(searchCtrl.text);
                                      }
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.person_add_alt_1_outlined,
                                          size: 16,
                                          color: Color(0xFFBA8A55),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Create new customer'
                                            '${searchCtrl.text.trim().isNotEmpty ? ' "${searchCtrl.text.trim()}"' : ''}',
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFFBA8A55),
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          showCreateForm
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons
                                                    .keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: const Color(0xFFBA8A55),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],

                            // Inline create form
                            if (showCreateForm) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2D6C5),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TextField(
                                      key: const Key('customer_name_field'),
                                      controller: newNameCtrl,
                                      focusNode: nameFocusNode,
                                      textInputAction: TextInputAction.next,
                                      decoration: const InputDecoration(
                                        labelText: 'Full Name *',
                                        isDense: true,
                                      ),
                                      onChanged: (_) {
                                        isNameManuallyEdited = true;
                                        setModalState(() => formError = null);
                                      },
                                      onSubmitted: (_) {
                                        if (newNameCtrl.text
                                            .trim()
                                            .isNotEmpty) {
                                          if (newPhoneCtrl.text
                                                  .trim()
                                                  .isNotEmpty ||
                                              newEmailCtrl.text
                                                  .trim()
                                                  .isNotEmpty) {
                                            doCreate();
                                          } else {
                                            phoneFocusNode.requestFocus();
                                          }
                                        }
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                    // ISD + phone
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        // ISD selector
                                        Container(
                                          height: 48,
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: const Color(0xFFCCC5BB),
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            color: const Color(0xFFFAF7F2),
                                          ),
                                          child: DropdownButtonHideUnderline(
                                            child: DropdownButton<String>(
                                              value: selectedIsd,
                                              isDense: true,
                                              style: GoogleFonts.inter(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w500,
                                                color: const Color(0xFF1E1C1A),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              items: CustomerInputClassifier
                                                  .isdCodes
                                                  .map(
                                                    (m) => DropdownMenuItem(
                                                      value: m['isd'],
                                                      child: Text(
                                                        '${m['isd']} ${m['code']}',
                                                        style:
                                                            GoogleFonts.inter(
                                                              fontSize: 12.5,
                                                            ),
                                                      ),
                                                    ),
                                                  )
                                                  .toList(),
                                              onChanged: (v) {
                                                if (v != null) {
                                                  setModalState(() {
                                                    selectedIsd = v;
                                                    formError = null;
                                                    duplicateCustomer = null;
                                                  });
                                                }
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            key: const Key(
                                              'customer_phone_field',
                                            ),
                                            controller: newPhoneCtrl,
                                            focusNode: phoneFocusNode,
                                            keyboardType: TextInputType.phone,
                                            textInputAction:
                                                TextInputAction.next,
                                            decoration: const InputDecoration(
                                              labelText: 'Phone',
                                              isDense: true,
                                            ),
                                            onChanged: (_) {
                                              isPhoneManuallyEdited = true;
                                              setModalState(() {
                                                formError = null;
                                                duplicateCustomer = null;
                                              });
                                            },
                                            onSubmitted: (_) {
                                              if (newNameCtrl.text
                                                  .trim()
                                                  .isNotEmpty) {
                                                doCreate();
                                              } else {
                                                nameFocusNode.requestFocus();
                                              }
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    TextField(
                                      key: const Key('customer_email_field'),
                                      controller: newEmailCtrl,
                                      focusNode: emailFocusNode,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.done,
                                      decoration: const InputDecoration(
                                        labelText: 'Email',
                                        isDense: true,
                                      ),
                                      onChanged: (_) {
                                        isEmailManuallyEdited = true;
                                        setModalState(() {
                                          formError = null;
                                          duplicateCustomer = null;
                                        });
                                      },
                                      onSubmitted: (_) {
                                        if (newNameCtrl.text
                                            .trim()
                                            .isNotEmpty) {
                                          doCreate();
                                        } else {
                                          nameFocusNode.requestFocus();
                                        }
                                      },
                                    ),
                                    if (duplicateCustomer != null) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        key: const Key(
                                          'customer_duplicate_alert',
                                        ),
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFF59E0B),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons.warning_amber_rounded,
                                                  size: 16,
                                                  color: Color(0xFFB45309),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    'Customer already exists',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: const Color(
                                                        0xFF92400E,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${duplicateCustomer!.name} (${duplicateCustomer!.phone ?? duplicateCustomer!.email ?? ""})',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: const Color(0xFF1E1C1A),
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            SizedBox(
                                              width: double.infinity,
                                              child: ElevatedButton(
                                                key: const Key(
                                                  'attach_duplicate_customer_button',
                                                ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(
                                                    0xFFB45309,
                                                  ),
                                                  foregroundColor: Colors.white,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 8,
                                                      ),
                                                ),
                                                onPressed: () {
                                                  setState(() {
                                                    _selectedCustomer =
                                                        duplicateCustomer!.name;
                                                    _selectedCustomerId =
                                                        duplicateCustomer!.id;
                                                    _customerPhone =
                                                        duplicateCustomer!
                                                            .phone;
                                                  });
                                                  _persistActiveSession();
                                                  Navigator.pop(ctx);
                                                  _showToast(
                                                    '${duplicateCustomer!.name} attached to sale',
                                                  );
                                                },
                                                child: Text(
                                                  'Attach Existing Customer',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else if (formError != null) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        formError!,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: const Color(0xFFDC2626),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    // Create & Attach button — disabled until a valid name is entered
                                    Builder(
                                      builder: (context) {
                                        final canCreate =
                                            !isCreating &&
                                            newNameCtrl.text.trim().isNotEmpty;
                                        return SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton(
                                            key: const Key(
                                              'create_and_attach_customer_button',
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF1E1C1A,
                                              ),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 10,
                                                  ),
                                            ),
                                            onPressed: canCreate
                                                ? doCreate
                                                : null,
                                            child: isCreating
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          color: Colors.white,
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : Text(
                                                    'Create & Attach',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF635A4F),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ).then((_) {
      listenerCleanup?.call();
    });
  }

  Widget _buildCustomerSearchTile({
    Key? key,
    required String name,
    required String subtitle,
    required VoidCallback onTap,
    bool isAttached = false,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: isAttached
            ? BoxDecoration(
                color: const Color(0xFFF2EDE5),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBA8A55)),
              )
            : null,
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: isAttached
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFFF2EDE5),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isAttached ? Colors.white : const Color(0xFFBA8A55),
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
                      Flexible(
                        child: Text(
                          name,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2C2720),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isAttached) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFF81C784)),
                          ),
                          child: Text(
                            'Attached',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2E7D32),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF8A8276),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (isAttached)
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: Color(0xFF2E7D32),
              ),
          ],
        ),
      ),
    );
  }

  void _addCustomItemInternal({
    required String name,
    required int priceMinor,
    int quantity = 1,
  }) {
    if (_locationId == null) {
      _showToast(
        'Cannot add items: No location configured for this business.',
        isError: true,
      );
      return;
    }
    final title = name.trim();
    if (title.isEmpty || priceMinor <= 0 || quantity <= 0) return;
    final displayPrice = (priceMinor / 100).round();
    final customProduct = PosProduct(
      id: 'CUSTOM-${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      variantSubtitle: 'Custom item',
      imageAsset: '',
      price: displayPrice,
      priceMinor: priceMinor,
      stockCount: 999999,
      isCustom: true,
      normalTags: const ['Custom'],
      highlightTag: 'Special',
    );
    _mutateCart(() {
      _cartItems.add(PosCartItem(product: customProduct, quantity: quantity));
    });
    _showToast('Custom item added to cart');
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

  void _showCreateCustomItemDialog() {
    final titleCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    bool isTouched = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final rawName = titleCtrl.text.trim();
          final rawPrice = priceCtrl.text.trim();
          final rawQty = qtyCtrl.text.trim();

          final parsedQty = int.tryParse(rawQty);
          final isQtyValid =
              parsedQty != null && parsedQty >= 1 && parsedQty <= 10000;

          final priceMinor = MoneyParser.parseRupeesToMinor(rawPrice);
          final priceError = isTouched
              ? MoneyParser.validateRupeeInput(rawPrice)
              : null;
          final nameError = isTouched && rawName.isEmpty
              ? 'Item name cannot be blank'
              : null;
          final qtyError = isTouched && !isQtyValid
              ? 'Quantity must be at least 1'
              : null;

          final isFormValid =
              rawName.isNotEmpty &&
              priceMinor != null &&
              priceMinor > 0 &&
              isQtyValid;

          return AlertDialog(
            backgroundColor: const Color(0xFFFAF7F2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 8,
            ),
            actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3ECE0),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    size: 18,
                    color: Color(0xFF8A5A2B),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Create Custom Item',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Non-catalog sale item for custom charges or tailored services.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF756D62),
                      ),
                    ),
                    const SizedBox(height: 18),
                    // Item Name
                    Text(
                      'Item Name / Description *',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF2C2720),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('custom_item_name_field'),
                      controller: titleCtrl,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: const Color(0xFF181513),
                      ),
                      decoration: InputDecoration(
                        hintText: 'e.g. Alteration charge, Gift wrapping',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13.5,
                          color: const Color(0xFFA1978A),
                        ),
                        errorText: nameError,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFDFD4C5),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFDFD4C5),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFF181513),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        setModalState(() {
                          isTouched = true;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    // Price and Quantity in Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Price
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Price (₹) *',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2C2720),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                key: const Key('custom_item_price_field'),
                                controller: priceCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  prefixText: '₹ ',
                                  prefixStyle: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF5A5248),
                                  ),
                                  hintText: '0.00',
                                  hintStyle: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    color: const Color(0xFFA1978A),
                                  ),
                                  errorText: priceError,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFF181513),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                onChanged: (_) {
                                  setModalState(() {
                                    isTouched = true;
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Quantity
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Quantity',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2C2720),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                key: const Key('custom_item_quantity_field'),
                                controller: qtyCtrl,
                                keyboardType: TextInputType.number,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  errorText: qtyError,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFF181513),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                onChanged: (_) {
                                  setModalState(() {
                                    isTouched = true;
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Informative helper text
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F4EE),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE8E2D6)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: Color(0xFF8A8276),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Custom items do not decrement inventory and appear as distinct lines on invoices.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                height: 1.35,
                                color: const Color(0xFF6B6358),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF5A5248),
                ),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                key: const Key('custom_item_add_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE8E3DC),
                  disabledForegroundColor: const Color(0xFFA89F91),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isFormValid
                    ? () {
                        Navigator.pop(ctx);
                        _addCustomItemInternal(
                          name: rawName,
                          priceMinor: priceMinor,
                          quantity: parsedQty,
                        );
                      }
                    : null,
                child: Text(
                  'Add to Cart',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showApplyDiscountDialog() {
    var selectedType = _discountType;
    final initialText = _discountInputValue > 0
        ? _formatInputValue(_discountInputValue)
        : '';
    final discountCtrl = TextEditingController(text: initialText);
    String? errorText;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          void setLocalError(String? message) {
            setDialogState(() {
              errorText = message;
            });
          }

          final currentInput = discountCtrl.text.trim();
          final parsed = double.tryParse(currentInput);
          double? previewDiscount;
          double? previewTotal;
          if (parsed != null && parsed >= 0) {
            final calc = SalesDiscountCalculator.calculateDiscountAmount(
              subtotal: _subtotal,
              type: selectedType,
              inputValue: parsed,
            );
            if (calc <= _subtotal &&
                (selectedType != SalesDiscountType.percentage ||
                    parsed <= 100)) {
              previewDiscount = calc;
              previewTotal = (_subtotal - calc).clamp(0.0, double.infinity);
            }
          }

          return AlertDialog(
            backgroundColor: const Color(0xFFFAF7F2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF0E4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.percent_rounded,
                    color: Color(0xFFBA8A55),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Apply Discount',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Discount Type',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF756C60),
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Segmented Type Selector: [ Percentage % ] [ Flat Amount ]
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFECE4D8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                selectedType = SalesDiscountType.percentage;
                                errorText = null;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color:
                                    selectedType == SalesDiscountType.percentage
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Percentage %',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      selectedType ==
                                          SalesDiscountType.percentage
                                      ? Colors.white
                                      : const Color(0xFF5E5448),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                selectedType = SalesDiscountType.flat;
                                errorText = null;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: selectedType == SalesDiscountType.flat
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Flat Amount',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: selectedType == SalesDiscountType.flat
                                      ? Colors.white
                                      : const Color(0xFF5E5448),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  Text(
                    selectedType == SalesDiscountType.percentage
                        ? 'Enter percentage to discount from subtotal:'
                        : 'Enter flat amount in rupees to discount:',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                  const SizedBox(height: 8),

                  TextField(
                    controller: discountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: selectedType == SalesDiscountType.percentage
                          ? 'Discount (%)'
                          : 'Discount (₹)',
                      prefixText: selectedType == SalesDiscountType.flat
                          ? '₹ '
                          : null,
                      hintText: selectedType == SalesDiscountType.percentage
                          ? 'e.g. 0.1, 10'
                          : 'e.g. 0.50, 50',
                      errorText: errorText,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFDFD4C5)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFDFD4C5)),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide(
                          color: Color(0xFFBA8A55),
                          width: 1.5,
                        ),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setLocalError(null);
                      } else {
                        setDialogState(() {});
                      }
                    },
                    onSubmitted: (_) {
                      _handleApplyDiscount(
                        ctx: ctx,
                        selectedType: selectedType,
                        rawText: discountCtrl.text,
                        setError: setLocalError,
                      );
                    },
                  ),

                  if (previewDiscount != null && previewTotal != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2D6C5)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Preview Total:',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF6B6358),
                            ),
                          ),
                          Text(
                            '₹${_formatCurrency(previewTotal, showDecimals: previewDiscount % 1 != 0 || previewTotal % 1 != 0)}  (-₹${_formatCurrency(previewDiscount, showDecimals: previewDiscount % 1 != 0)})',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E7E34),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              if (_discountInputValue > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB3261E),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _mutateCart(() {
                      _discountInputValue = 0.0;
                    });
                    _showToast('Discount removed');
                  },
                  child: Text(
                    'Remove Discount',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  _handleApplyDiscount(
                    ctx: ctx,
                    selectedType: selectedType,
                    rawText: discountCtrl.text,
                    setError: setLocalError,
                  );
                },
                child: Text(
                  'Apply',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _handleApplyDiscount({
    required BuildContext ctx,
    required SalesDiscountType selectedType,
    required String rawText,
    required void Function(String?) setError,
  }) {
    final validationError = SalesDiscountCalculator.validateDiscount(
      subtotal: _subtotal,
      type: selectedType,
      text: rawText,
    );

    if (validationError != null) {
      setError(validationError);
      return;
    }

    final parsed = double.tryParse(rawText.trim()) ?? 0.0;
    if (parsed == 0.0) {
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountInputValue = 0.0;
      });
      _showToast('Discount removed');
      return;
    }

    if (selectedType == SalesDiscountType.percentage) {
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountType = SalesDiscountType.percentage;
        _discountInputValue = parsed;
      });
      _showToast('${_formatInputValue(parsed)}% discount applied');
    } else {
      final calculated = SalesDiscountCalculator.calculateDiscountAmount(
        subtotal: _subtotal,
        type: selectedType,
        inputValue: parsed,
      );
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountType = SalesDiscountType.flat;
        _discountInputValue = calculated;
      });
      _showToast('₹${_formatCurrency(calculated)} discount applied');
    }
  }

  void _showAddNoteDialog() {
    final noteCtrl = TextEditingController(text: _saleNote ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFDFD4C5)),
        ),
        title: Text(
          'Order Note',
          style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. Gift wrapping requested, delivery by evening',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _saleNote = noteCtrl.text.trim();
              });
              _showToast('Note attached to sale');
            },
            child: const Text('Save Note'),
          ),
        ],
      ),
    );
  }

  void _showSplitPaymentDialog({VoidCallback? onConfirmed}) {
    if (_cartItems.isEmpty) {
      _showToast('Add items to cart before configuring split payment.');
      return;
    }

    if (!_hasValidQuote) {
      _showToast(
        _quoteErrorMessage ??
            'Calculating taxes… please wait before configuring payment.',
        isError: true,
      );
      if (_quoteState == QuoteState.error) _triggerTaxQuote(immediate: true);
      return;
    }
    final paymentQuoteRevision = _quoteRevision;
    final totalPayableMinor = _totalAmountMinor;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _SplitPaymentDialog(
        totalPayableMinor: totalPayableMinor,
        existingAllocations: _paymentState.allocations,
        cartHasDecimals: _cartHasDecimals,
        onConfirmed: (allocations) {
          if (!_hasValidQuote || paymentQuoteRevision != _quoteRevision) {
            _showToast(
              'The tax quote changed. Review the total and configure split payment again.',
              isError: true,
            );
            return;
          }
          setState(() {
            _paymentState = CartPaymentState(
              mode: PaymentMode.split,
              allocations: allocations,
              isConfirmed: true,
              confirmedTotalMinor: totalPayableMinor,
            );
            _persistActiveSession();
          });
          onConfirmed?.call();
          _showToast('Split payment configured');
        },
      ),
    );
  }
}

class _SplitPaymentDialog extends StatefulWidget {
  final int totalPayableMinor;
  final List<PaymentAllocation> existingAllocations;
  final bool cartHasDecimals;
  final ValueChanged<List<PaymentAllocation>> onConfirmed;

  const _SplitPaymentDialog({
    required this.totalPayableMinor,
    required this.existingAllocations,
    required this.cartHasDecimals,
    required this.onConfirmed,
  });

  @override
  State<_SplitPaymentDialog> createState() => _SplitPaymentDialogState();
}

class _SplitRowItem {
  String group; // 'Cash' or 'Online'
  String method; // 'cash', 'upi', 'card', 'bank_transfer', 'other'
  final TextEditingController controller;

  _SplitRowItem({
    required this.group,
    required this.method,
    required String initialValue,
  }) : controller = TextEditingController(text: initialValue);

  void dispose() {
    controller.dispose();
  }
}

class _SplitPaymentDialogState extends State<_SplitPaymentDialog> {
  final List<_SplitRowItem> _rows = [];

  @override
  void initState() {
    super.initState();
    if (widget.existingAllocations.isNotEmpty) {
      for (final alloc in widget.existingAllocations) {
        final isCash = alloc.method.toLowerCase() == 'cash';
        final initial = (alloc.amountMinor / 100).toStringAsFixed(
          widget.cartHasDecimals ? 2 : 0,
        );
        final row = _SplitRowItem(
          group: isCash ? 'Cash' : 'Online',
          method: isCash ? 'cash' : alloc.method,
          initialValue: initial,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      }
    } else {
      // Default initial split: roughly half Cash, other half Online (UPI)
      final halfMinor = (widget.totalPayableMinor / 2).floor();
      final otherHalfMinor = widget.totalPayableMinor - halfMinor;
      final halfStr = (halfMinor / 100).toStringAsFixed(
        widget.cartHasDecimals ? 2 : 0,
      );
      final otherHalfStr = (otherHalfMinor / 100).toStringAsFixed(
        widget.cartHasDecimals ? 2 : 0,
      );

      final row1 = _SplitRowItem(
        group: 'Cash',
        method: 'cash',
        initialValue: halfStr,
      );
      row1.controller.addListener(_onAmountChanged);
      _rows.add(row1);

      final row2 = _SplitRowItem(
        group: 'Online',
        method: 'upi',
        initialValue: otherHalfStr,
      );
      row2.controller.addListener(_onAmountChanged);
      _rows.add(row2);
    }
  }

  void _onAmountChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.controller.removeListener(_onAmountChanged);
      row.dispose();
    }
    super.dispose();
  }

  int get _allocatedMinor {
    int sum = 0;
    for (final row in _rows) {
      final clean = row.controller.text
          .replaceAll(',', '')
          .replaceAll(' ', '')
          .trim();
      final val = double.tryParse(clean);
      if (val != null && val > 0) {
        sum += (val * 100).round();
      }
    }
    return sum;
  }

  int get _remainingMinor => widget.totalPayableMinor - _allocatedMinor;

  bool get _canConfirm =>
      _allocatedMinor == widget.totalPayableMinor &&
      widget.totalPayableMinor > 0;

  String _formatAmount(num amount) {
    if (widget.cartHasDecimals) {
      return amount.toStringAsFixed(2);
    }
    return amount.round().toString();
  }

  void _addRow() {
    setState(() {
      final hasCash = _rows.any((r) => r.group == 'Cash');
      final remainingAmount = _remainingMinor > 0
          ? (_remainingMinor / 100).toStringAsFixed(
              widget.cartHasDecimals ? 2 : 0,
            )
          : '0';

      if (!hasCash) {
        final row = _SplitRowItem(
          group: 'Cash',
          method: 'cash',
          initialValue: remainingAmount,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      } else {
        final usedOnlineMethods = _rows
            .where((r) => r.group == 'Online')
            .map((r) => r.method)
            .toSet();
        String nextMethod = 'card';
        if (usedOnlineMethods.contains('card')) {
          if (!usedOnlineMethods.contains('bank_transfer')) {
            nextMethod = 'bank_transfer';
          } else if (!usedOnlineMethods.contains('upi')) {
            nextMethod = 'upi';
          } else {
            nextMethod = 'other';
          }
        }
        final row = _SplitRowItem(
          group: 'Online',
          method: nextMethod,
          initialValue: remainingAmount,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      }
    });
  }

  void _confirm() {
    if (!_canConfirm) return;
    final List<PaymentAllocation> allocations = [];
    for (final row in _rows) {
      final clean = row.controller.text
          .replaceAll(',', '')
          .replaceAll(' ', '')
          .trim();
      final val = double.tryParse(clean);
      final minor = (val != null && val > 0) ? (val * 100).round() : 0;
      if (minor > 0) {
        allocations.add(
          PaymentAllocation(
            method: row.group == 'Cash' ? 'cash' : row.method,
            amountMinor: minor,
          ),
        );
      }
    }
    Navigator.of(context).pop();
    widget.onConfirmed(allocations);
  }

  @override
  Widget build(BuildContext context) {
    final totalPayable = widget.totalPayableMinor / 100;
    final allocated = _allocatedMinor / 100;
    final remaining = (_remainingMinor.abs()) / 100;
    final isExact = _remainingMinor == 0;

    return AlertDialog(
      backgroundColor: const Color(0xFFFAF7F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFDFD4C5)),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF0E4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.call_split_rounded,
              color: Color(0xFFBA8A55),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Split Payment',
              style: GoogleFonts.inter(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Total Payable Box
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3ECE1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDFD4C5)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total Payable',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B6358),
                      ),
                    ),
                    Text(
                      '₹${_formatAmount(totalPayable)}',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF181513),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Rows
              ..._rows.asMap().entries.map((entry) {
                final index = entry.key;
                final row = entry.value;
                final isCash = row.group == 'Cash';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isCash
                                    ? Icons.payments_outlined
                                    : Icons.phonelink_ring_outlined,
                                size: 15,
                                color: isCash
                                    ? const Color(0xFF1E7E34)
                                    : const Color(0xFFBA8A55),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                row.group,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B6358),
                                ),
                              ),
                            ],
                          ),
                          if (_rows.length > 2)
                            InkWell(
                              onTap: () {
                                setState(() {
                                  final removed = _rows.removeAt(index);
                                  removed.controller.removeListener(
                                    _onAmountChanged,
                                  );
                                  removed.dispose();
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Text(
                                  'Remove',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFB3261E),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (!isCash) ...[
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFDFD4C5),
                                ),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: row.method,
                                  isDense: true,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF181513),
                                  ),
                                  icon: const Icon(
                                    Icons.arrow_drop_down,
                                    color: Color(0xFF6B6358),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'upi',
                                      child: Text('UPI'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'card',
                                      child: Text('Card'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'bank_transfer',
                                      child: Text('Bank Transfer'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'other',
                                      child: Text('Other'),
                                    ),
                                  ],
                                  onChanged: (newMethod) {
                                    if (newMethod != null) {
                                      setState(() {
                                        row.method = newMethod;
                                      });
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: TextField(
                              controller: row.controller,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                              decoration: InputDecoration(
                                prefixText: '₹ ',
                                prefixStyle: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B6358),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFDFD4C5),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFDFD4C5),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFBA8A55),
                                    width: 1.5,
                                  ),
                                ),
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),

              // + Add Payment Method
              TextButton.icon(
                icon: const Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: Color(0xFFBA8A55),
                ),
                label: Text(
                  '+ Add Payment Method',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFBA8A55),
                  ),
                ),
                onPressed: _addRow,
              ),

              const SizedBox(height: 10),
              const Divider(height: 1, color: Color(0xFFDFD4C5)),
              const SizedBox(height: 12),

              // Live Summary: Allocated & Remaining
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Allocated',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                  Text(
                    '₹${_formatAmount(allocated)}',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Remaining',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isExact
                          ? const Color(0xFF1E7E34)
                          : const Color(0xFFB3261E),
                    ),
                  ),
                  Text(
                    '₹${_formatAmount(remaining)}',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: isExact
                          ? const Color(0xFF1E7E34)
                          : const Color(0xFFB3261E),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: GoogleFonts.inter(color: const Color(0xFF6B6358)),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E1C1A),
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF7A7065),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          onPressed: _canConfirm ? _confirm : null,
          child: Text(
            'Confirm Split',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
