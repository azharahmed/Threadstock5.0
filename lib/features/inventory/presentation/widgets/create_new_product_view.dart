import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/business/current_business_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/brand_repository.dart';
import '../../data/category_repository.dart';
import '../../data/location_repository.dart';
import '../../data/product_media_repository.dart';
import '../../data/product_repository.dart';
import '../../data/supplier_repository.dart';
import '../../domain/models/brand.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_category.dart';
import '../../domain/models/product_image_item.dart';
import '../../domain/models/stock_location.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/inventory_change_notifier.dart';
import '../../../../core/widgets/dialog_controller_scope.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../providers/brand_provider.dart';
import '../providers/category_provider.dart';
import '../providers/collection_provider.dart';
import '../../domain/models/product_collection.dart';
import 'package:collection/collection.dart';
import '../../data/variant_option_repository.dart';
import '../../domain/models/variant_option_value.dart';
import '../../domain/services/sku_generator_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'create_new_product/create_product_models.dart';
part 'create_new_product/create_product_widgets.dart';
part 'create_new_product/create_product_persistence.dart';
part 'create_new_product/create_product_media.dart';
part 'create_new_product/create_product_variants.dart';
part 'create_new_product/create_product_variants_table.dart';
part 'create_new_product/create_product_entity_modals.dart';
part 'create_new_product/create_product_form_cards.dart';

class CreateNewProductView extends StatefulWidget {
  const CreateNewProductView({
    super.key,
    this.onSaveDraft,
    this.onPublishProduct,
    this.onBack,
    this.brandRepository,
    this.brandProvider,
    this.categoryRepository,
    this.categoryProvider,
    this.mediaRepository,
    this.productRepository,
    this.supplierRepository,
    this.locationRepository,
    this.initialProductId,
    this.businessId,
    this.onPublishSuccess,
    this.onDraftSaved,
  });

  final VoidCallback? onSaveDraft;
  final FutureOr<void> Function()? onPublishProduct;
  final VoidCallback? onBack;
  final BrandRepository? brandRepository;
  final BrandProvider? brandProvider;
  final CategoryRepository? categoryRepository;
  final CategoryProvider? categoryProvider;
  final ProductMediaRepository? mediaRepository;
  final ProductRepository? productRepository;
  final SupplierRepository? supplierRepository;
  final LocationRepository? locationRepository;
  final String? initialProductId;
  final String? businessId;
  final ValueChanged<Product>? onPublishSuccess;
  final ValueChanged<Product>? onDraftSaved;

  @override
  State<CreateNewProductView> createState() => _CreateNewProductViewState();
}


class _CreateNewProductViewState extends State<CreateNewProductView> {
  void _updateState(VoidCallback fn) => setState(fn);
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _costPriceController = TextEditingController();
  final TextEditingController _retailPriceController = TextEditingController();
  final TextEditingController _skuController = TextEditingController();
  final FocusNode _skuFocusNode = FocusNode();
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _costFocusNode = FocusNode();
  final FocusNode _retailFocusNode = FocusNode();

  final GlobalKey _validationSummaryKey = GlobalKey();

  List<String> _validationErrors = [];
  bool _hasAttemptedPublish = false;

  Timer? _skuDebounceTimer;
  String _lastCascadedBaseSku = '';
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _openingStockController = TextEditingController();
  final TextEditingController _reorderPointController = TextEditingController();

  bool _hasVariants = false;
  final List<String> _generatorColors = [];
  final List<String> _generatorSizes = [];
  List<String> _availableColors = [...VariantOptionRepository.defaultColors];
  List<String> _availableSizes = [...VariantOptionRepository.defaultSizes];
  final TextEditingController _customColorController = TextEditingController();
  final TextEditingController _customSizeController = TextEditingController();
  final List<StagedVariantItem> _stagedVariants = [];

  late final BrandProvider _brandProvider;
  List<Brand> _brands = [];
  bool _isLoadingBrands = true;
  String? _selectedBrandId;
  String? _selectedBrand;
  String? _brandError;

  late final CategoryProvider _categoryProvider;
  List<ProductCategory> _categories = [];
  bool _isLoadingCategories = true;
  String? _selectedCategoryId;
  String? _selectedCategory;
  String? _categoryError;

  late final CollectionProvider _collectionProvider;
  List<ProductCollection> _collections = [];
  bool _isLoadingCollections = true;
  String? _selectedCollectionId;
  String? _selectedCollection;

  late final ProductMediaRepository _mediaRepository;
  final List<ProductImageItem> _images = [];
  int _selectedImageIndex = 0;
  bool _isPickingImages = false;
  final Set<String> _uploadingImageIds = {};
  final Map<String, ProductMediaUploadException> _imageUploadErrors = {};
  int _formContextGeneration = 0;
  int _businessContextGeneration = 0;
  int _productDataLoadGeneration = 0;
  int _mostUsedTagsGeneration = 0;
  String? _activeBusinessId;
  String? _selectedMediaTabOptionId;
  List<VariantOptionValue> _loadedColorOptionValues = [];


  late final SupplierRepository _supplierRepository;
  List<Supplier> _suppliers = [];
  bool _isLoadingSuppliers = false;
  String? _selectedSupplierId;
  String? _selectedSupplier;
  String? _supplierError;

  String? _selectedTaxCategory;
  String? _taxCategoryError;

  String? _nameError;
  String? _pricingError;
  String? _skuError;

  late final ProductRepository _productRepository;
  String? _savedProductId;
  bool _isSavingDraft = false;
  bool _isPublishing = false;
  Map<String, dynamic>? _lastSavedSnapshot;

  final List<String> _tags = [];
  List<String> _mostUsedTags = [];


  bool _trackStockLevels = true;
  late final LocationRepository _locationRepository;
  List<StockLocation> _locations = [];
  bool _isLoadingLocations = true;
  String? _selectedLocationId;
  String? _selectedLocationName;
  String? _locationError;


  late final ScrollController _scrollController;
  bool _isScrolled = false;


  @override
  void didUpdateWidget(covariant CreateNewProductView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final businessChanged = oldWidget.businessId != widget.businessId;
    final productChanged =
        oldWidget.initialProductId != widget.initialProductId;
    if (businessChanged) {
      _formContextGeneration++;
      _businessContextGeneration++;
      _productDataLoadGeneration++;
      _activeBusinessId = _effectiveBusinessId;
      _savedProductId = productChanged ? widget.initialProductId : null;
      _resetForm(clearContextOptions: true);
      _loadMostUsedTags();
      _loadVariantOptionValues();
      _loadSuppliers();
      _loadLocations();
      if (productChanged && widget.initialProductId != null) {
        _loadInitialProductData();
      }
      return;
    }
    if (productChanged) {
      _formContextGeneration++;
      _productDataLoadGeneration++;
      _savedProductId = widget.initialProductId;
      _resetForm();
      if (widget.initialProductId != null &&
          widget.initialProductId!.isNotEmpty) {
        _loadInitialProductData();
      }
    }
  }

  String? get _effectiveBusinessId =>
      widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;


  bool _isCurrentFormOperation({
    required int generation,
    required String? businessId,
    required String? productId,
  }) =>
      mounted &&
      generation == _formContextGeneration &&
      businessId == _effectiveBusinessId &&
      productId == _savedProductId;


  @override
  void initState() {
    super.initState();
    _activeBusinessId = _effectiveBusinessId;
    CurrentBusinessService.instance.addListener(
      _handleBusinessContextChanged,
    );
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    _skuFocusNode.addListener(_onSkuFocusChanged);
    _skuController.addListener(_onSkuControllerChanged);
    _trackStockLevels = widget.businessId != null;
    _brandProvider =
        widget.brandProvider ??
        (widget.brandRepository != null
            ? BrandProvider(repository: widget.brandRepository)
            : BrandProvider.shared);
    _brands = _brandProvider.brands;
    _isLoadingBrands = _brands.isEmpty;
    _brandProvider.addListener(_onBrandProviderChanged);

    _categoryProvider =
        widget.categoryProvider ??
        (widget.categoryRepository != null
            ? CategoryProvider(repository: widget.categoryRepository)
            : CategoryProvider.shared);
    _categories = _categoryProvider.categories;
    _isLoadingCategories = _categories.isEmpty;
    _categoryProvider.addListener(_onCategoryProviderChanged);

    _collectionProvider = CollectionProvider.shared;
    _collections = _collectionProvider.collections;
    _isLoadingCollections = _collections.isEmpty;
    _collectionProvider.addListener(_onCollectionProviderChanged);

    _mediaRepository = widget.mediaRepository ?? ProductMediaRepository();
    _supplierRepository = widget.supplierRepository ?? SupplierRepository();
    _locationRepository = widget.locationRepository ?? LocationRepository();
    _productRepository = widget.productRepository ?? ProductRepository();
    _savedProductId = widget.initialProductId;
    _loadBrands();
    _loadCategories();
    _loadCollections();
    _loadSuppliers();
    _loadLocations();
    _loadMostUsedTags();
    _loadVariantOptionValues();
    if (widget.initialProductId != null &&
        widget.initialProductId!.isNotEmpty) {
      _loadInitialProductData();
    } else {
      _lastSavedSnapshot = _takeFormSnapshot();
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(
      _handleBusinessContextChanged,
    );
    _brandProvider.removeListener(_onBrandProviderChanged);
    _categoryProvider.removeListener(_onCategoryProviderChanged);
    _collectionProvider.removeListener(_onCollectionProviderChanged);
    _nameController.dispose();
    _descriptionController.dispose();
    _costPriceController.dispose();
    _retailPriceController.dispose();
    _skuDebounceTimer?.cancel();
    _skuFocusNode.removeListener(_onSkuFocusChanged);
    _skuFocusNode.dispose();
    _nameFocusNode.dispose();
    _costFocusNode.dispose();
    _retailFocusNode.dispose();
    _skuController.removeListener(_onSkuControllerChanged);
    _skuController.dispose();
    _barcodeController.dispose();
    _openingStockController.dispose();
    _reorderPointController.dispose();
    _customColorController.dispose();
    _customSizeController.dispose();
    for (final v in _stagedVariants) {
      v.dispose();
    }
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }


  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );


  bool get _isFormBlank =>
      _nameController.text.trim().isEmpty &&
      _descriptionController.text.trim().isEmpty &&
      _costPriceController.text.trim().isEmpty &&
      _retailPriceController.text.trim().isEmpty &&
      _skuController.text.trim().isEmpty &&
      _barcodeController.text.trim().isEmpty &&
      _openingStockController.text.trim().isEmpty &&
      _reorderPointController.text.trim().isEmpty &&
      _images.isEmpty &&
      _tags.isEmpty;


  @visibleForTesting
  String? get savedProductId => _savedProductId;

  @visibleForTesting
  Future<void> testShowPossibleMatchReviewDialog(Product match) =>
      _showPossibleMatchReviewDialog(match);


  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final formContent = Padding(
          padding: const EdgeInsets.only(
            left: 24,
            right: 24,
            top: 14,
            bottom: 36,
          ),
          child: LayoutBuilder(
            builder: (context, innerConstraints) {
              final isWide = innerConstraints.maxWidth >= 980;
              if (isWide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildValidationSummary(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left Column (isolated repaint layer)
                        Expanded(
                          flex: 60,
                          child: RepaintBoundary(
                            child: Column(
                              children: [
                                _buildProductInfoCard(),
                                const SizedBox(height: 20),
                                _buildSupplierTaxCard(),
                                const SizedBox(height: 20),
                                RepaintBoundary(
                                  child: _buildVariantsConfigurationCard(),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        // Right Column (isolated repaint layer)
                        Expanded(
                          flex: 40,
                          child: RepaintBoundary(
                            child: Column(
                              children: [
                                _buildProductImageryCard(),
                                const SizedBox(height: 20),
                                _buildInventorySettingsCard(),
                                const SizedBox(height: 20),
                                _buildSummaryCard(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              }

              // Stacked on smaller screens
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildValidationSummary(),
                  _buildProductInfoCard(),
                  const SizedBox(height: 20),
                  _buildSupplierTaxCard(),
                  const SizedBox(height: 20),
                  _buildVariantsConfigurationCard(),
                  const SizedBox(height: 20),
                  _buildProductImageryCard(),
                  const SizedBox(height: 20),
                  _buildInventorySettingsCard(),
                  const SizedBox(height: 20),
                  _buildSummaryCard(),
                ],
              );
            },
          ),
        );

        if (constraints.maxHeight.isFinite) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildStickyHeader(),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  child: formContent,
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          controller: _scrollController,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [_buildStickyHeader(), formContent],
          ),
        );
      },
    );
  }


  static const List<String> _standardApparelSizeOrder = [
    'XXS',
    'XS',
    'S',
    'M',
    'L',
    'XL',
    'XXL',
    '2XL',
    'XXXL',
    '3XL',
    '4XL',
    '5XL',
    '6XL',
  ];

  static int _compareSizes(String a, String b) {
    final aNorm = a.trim().toUpperCase();
    final bNorm = b.trim().toUpperCase();

    int getOrder(String s) {
      final idx = _standardApparelSizeOrder.indexOf(s);
      return idx != -1 ? idx : 999;
    }

    final orderA = getOrder(aNorm);
    final orderB = getOrder(bNorm);

    if (orderA != 999 || orderB != 999) {
      if (orderA != orderB) {
        return orderA.compareTo(orderB);
      }
      return aNorm.compareTo(bNorm);
    }

    // Both are custom/non-standard:
    final numA = num.tryParse(aNorm);
    final numB = num.tryParse(bNorm);
    if (numA != null && numB != null) {
      return numA.compareTo(numB);
    }

    return a.compareTo(b);
  }

  static List<String> _sortSizes(Iterable<String> sizes) {
    final list = sizes.toList();
    list.sort(_compareSizes);
    return list;
  }


  TextStyle get _vColStyle => GoogleFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: const Color(0xFF64748B),
  );


}


// ── Inventory Tracking Card ──────────────────────────────────────────────────


