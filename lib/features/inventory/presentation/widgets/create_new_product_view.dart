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

class FormValidationError {
  final String fieldKey;
  final String sectionId;
  final String summaryMessage;
  final GlobalKey key;
  final VoidCallback? onFocus;

  const FormValidationError({
    required this.fieldKey,
    required this.sectionId,
    required this.summaryMessage,
    required this.key,
    this.onFocus,
  });
}

class StagedVariantItem {
  String id;
  String sku;
  String? color;
  String? size;
  String? material;
  int costPriceCents;
  int retailPriceCents;
  int openingStock;
  String status;
  bool isEnabled;
  bool isCostOverridden;
  bool isRetailOverridden;
  bool isSkuManuallyOverridden;

  final GlobalKey rowKey = GlobalKey();
  String? skuError;
  String? retailError;
  String? costError;

  String get displayLabel {
    final c = color?.trim();
    final s = size?.trim();
    if (c != null && c.isNotEmpty && s != null && s.isNotEmpty) {
      return '$c / $s';
    }
    if (c != null && c.isNotEmpty) return c;
    if (s != null && s.isNotEmpty) return s;
    return 'Variant';
  }

  late final TextEditingController skuController;
  late final TextEditingController costController;
  late final TextEditingController retailController;
  late final TextEditingController stockController;

  StagedVariantItem({
    required this.id,
    required this.sku,
    this.color,
    this.size,
    this.material,
    required this.costPriceCents,
    required this.retailPriceCents,
    this.openingStock = 0,
    this.status = 'active',
    this.isEnabled = true,
    this.isCostOverridden = false,
    this.isRetailOverridden = false,
    this.isSkuManuallyOverridden = false,
    this.skuError,
    this.retailError,
    this.costError,
  }) {
    skuController = TextEditingController(text: sku);
    costController = TextEditingController(
      text: (costPriceCents / 100).toStringAsFixed(2),
    );
    retailController = TextEditingController(
      text: (retailPriceCents / 100).toStringAsFixed(2),
    );
    stockController = TextEditingController(text: '$openingStock');
  }

  void syncControllers() {
    if (skuController.text != sku) skuController.text = sku;
    final costStr = (costPriceCents / 100).toStringAsFixed(2);
    if (costController.text != costStr) costController.text = costStr;
    final retailStr = (retailPriceCents / 100).toStringAsFixed(2);
    if (retailController.text != retailStr) retailController.text = retailStr;
    final stockStr = '$openingStock';
    if (stockController.text != stockStr) stockController.text = stockStr;
  }

  void dispose() {
    skuController.dispose();
    costController.dispose();
    retailController.dispose();
    stockController.dispose();
  }

  double get marginPercentage {
    if (retailPriceCents <= 0) return 0.0;
    return ((retailPriceCents - costPriceCents) / retailPriceCents) * 100.0;
  }
}

class _CreateNewProductViewState extends State<CreateNewProductView> {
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

  String? _getColorOptionId(String colorName) {
    final normalized = VariantOptionValue.normalize(colorName);
    final found = _loadedColorOptionValues.firstWhereOrNull(
      (v) => v.normalizedValue == normalized,
    );
    if (found != null) return found.id;
    final sysIdx = VariantOptionRepository.defaultColors.indexWhere(
      (c) => VariantOptionValue.normalize(c) == normalized,
    );
    if (sysIdx != -1) {
      return 'sys_color_$sysIdx';
    }
    return 'custom_color_$normalized';
  }

  String _getColorDisplayName(String? colorOptionValueId) {
    if (colorOptionValueId == null) return 'General';
    final match = _loadedColorOptionValues.firstWhereOrNull(
      (v) => v.id == colorOptionValueId,
    );
    if (match != null) return match.value;
    for (final c in _generatorColors) {
      if (_getColorOptionId(c) == colorOptionValueId) return c;
    }
    return 'Color';
  }

  Color? _getSwatchColor(String colorName) {
    final lower = colorName.trim().toLowerCase();
    switch (lower) {
      case 'grey':
      case 'gray':
        return const Color(0xFF6B7280);
      case 'off white':
      case 'offwhite':
        return const Color(0xFFF5F5F0);
      case 'white':
        return const Color(0xFFFFFFFF);
      case 'black':
        return const Color(0xFF111827);
      case 'navy':
        return const Color(0xFF0F172A);
      case 'charcoal':
        return const Color(0xFF475569);
      case 'cream':
        return const Color(0xFFE2D9C8);
      case 'burgundy':
        return const Color(0xFF7F1D1D);
      case 'red':
        return const Color(0xFFEF4444);
      case 'blue':
        return const Color(0xFF3B82F6);
      case 'beige':
        return const Color(0xFFD4B996);
      default:
        return null;
    }
  }

  List<ProductImageItem> get _currentTabImages {
    if (!_hasVariants || _generatorColors.isEmpty) {
      return _images;
    }
    if (_selectedMediaTabOptionId == null) {
      return _images.where((img) => img.colorOptionValueId == null).toList();
    }
    return _images
        .where((img) => img.colorOptionValueId == _selectedMediaTabOptionId)
        .toList();
  }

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

  List<String> get _availableSuggestions {
    final selectedLower = _tags.map((t) => t.toLowerCase()).toSet();
    return _mostUsedTags
        .where((t) => !selectedLower.contains(t.toLowerCase()))
        .toList();
  }

  Future<void> _loadMostUsedTags() async {
    final loadGeneration = ++_mostUsedTagsGeneration;
    final businessId = _effectiveBusinessId;
    try {
      final list = await _productRepository.getMostUsedTags(
        businessId: businessId,
        limit: 10,
      );
      if (!mounted ||
          loadGeneration != _mostUsedTagsGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      setState(() {
        _mostUsedTags = list;
      });
    } catch (e) {
      debugPrint('[CreateNewProductView] Error loading most used tags: $e');
    }
  }

  bool _trackStockLevels = true;
  late final LocationRepository _locationRepository;
  List<StockLocation> _locations = [];
  bool _isLoadingLocations = true;
  String? _selectedLocationId;
  String? _selectedLocationName;
  String? _locationError;

  String get _calculatedGrossMargin {
    final cost = double.tryParse(_costPriceController.text.trim());
    final price = double.tryParse(_retailPriceController.text.trim());
    if (cost == null || price == null || price <= 0) {
      return '—';
    }
    final margin = ((price - cost) / price) * 100;
    return '${margin.toStringAsFixed(2)}%';
  }

  late final ScrollController _scrollController;
  bool _isScrolled = false;

  void _onScroll() {
    final scrolled =
        _scrollController.hasClients && _scrollController.offset > 8;
    if (scrolled != _isScrolled) {
      setState(() {
        _isScrolled = scrolled;
      });
    }
  }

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

  void _handleBusinessContextChanged() {
    if (!mounted) return;
    final nextBusinessId = _effectiveBusinessId;
    if (nextBusinessId == _activeBusinessId) return;
    _activeBusinessId = nextBusinessId;
    _formContextGeneration++;
    _businessContextGeneration++;
    _productDataLoadGeneration++;
    _savedProductId = null;
    _isSavingDraft = false;
    _isPublishing = false;
    _resetForm(clearContextOptions: true);
    _loadMostUsedTags();
    _loadVariantOptionValues();
    _loadSuppliers();
    _loadLocations();
  }

  bool _isCurrentFormOperation({
    required int generation,
    required String? businessId,
    required String? productId,
  }) =>
      mounted &&
      generation == _formContextGeneration &&
      businessId == _effectiveBusinessId &&
      productId == _savedProductId;

  void _onImageUploadStarted({
    required ProductImageItem image,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    setState(() {
      _uploadingImageIds.add(image.id);
      _imageUploadErrors.remove(image.id);
    });
  }

  void _onImageUploadCompleted({
    required ProductImageItem stagedImage,
    required ProductImageItem savedImage,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    final imageIndex = _images.indexWhere(
      (entry) => entry.id == stagedImage.id,
    );
    setState(() {
      _uploadingImageIds.remove(stagedImage.id);
      _imageUploadErrors.remove(stagedImage.id);
      if (imageIndex >= 0) _images[imageIndex] = savedImage;
    });
  }

  void _onImageUploadFailed({
    required ProductMediaUploadException error,
    required int generation,
    required String? businessId,
    required String? productId,
  }) {
    if (!_isCurrentFormOperation(
      generation: generation,
      businessId: businessId,
      productId: productId,
    )) {
      return;
    }
    setState(() {
      _uploadingImageIds.remove(error.itemId);
      _imageUploadErrors[error.itemId] = error;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.displayMessage),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _resetForm({bool clearContextOptions = false}) {
    setState(() {
      _nameController.clear();
      _descriptionController.clear();
      _costPriceController.clear();
      _retailPriceController.clear();
      _skuController.clear();
      _barcodeController.clear();
      _openingStockController.clear();
      _reorderPointController.clear();
      _selectedBrandId = null;
      _selectedBrand = null;
      _selectedCategoryId = null;
      _selectedCategory = null;
      _selectedCollectionId = null;
      _selectedCollection = null;
      _selectedSupplierId = null;
      _selectedSupplier = null;
      _selectedLocationId = null;
      _selectedLocationName = null;
      if (clearContextOptions) {
        _brands = [];
        _categories = [];
        _collections = [];
        _suppliers = [];
        _locations = [];
        _isLoadingBrands = true;
        _isLoadingCategories = true;
        _isLoadingCollections = true;
        _isLoadingSuppliers = true;
        _isLoadingLocations = true;
      }
      _selectedTaxCategory = null;
      _tags.clear();
      _images.clear();
      _uploadingImageIds.clear();
      _imageUploadErrors.clear();
      _isPickingImages = false;
      _isSavingDraft = false;
      _isPublishing = false;
      _hasVariants = false;
      _generatorColors.clear();
      _generatorSizes.clear();
      _customColorController.clear();
      _customSizeController.clear();
      _lastCascadedBaseSku = '';
      _skuDebounceTimer?.cancel();
      _stagedVariants.clear();
      _lastSavedSnapshot = _takeFormSnapshot();
    });
  }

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

  int get _defaultCostCents {
    final costStr = _costPriceController.text
        .replaceAll('₹', '')
        .replaceAll(',', '')
        .trim();
    final val = double.tryParse(costStr) ?? 0.0;
    return (val * 100).round();
  }

  int get _defaultRetailCents {
    final retailStr = _retailPriceController.text
        .replaceAll('₹', '')
        .replaceAll(',', '')
        .trim();
    final val = double.tryParse(retailStr) ?? 0.0;
    return (val * 100).round();
  }

  int get _totalOpeningUnits {
    if (!_trackStockLevels) return 0;
    if (!_hasVariants) {
      return int.tryParse(_openingStockController.text.trim()) ?? 0;
    }
    return _stagedVariants
        .where((v) => v.isEnabled)
        .fold(0, (sum, v) => sum + v.openingStock);
  }

  String _formatPriceDisplay(int cents) {
    final rupees = cents / 100.0;
    if (rupees == rupees.roundToDouble()) {
      final intVal = rupees.toInt();
      final formatted = intVal.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (Match m) => '${m[1]},',
      );
      return '₹$formatted';
    } else {
      return '₹${rupees.toStringAsFixed(2)}';
    }
  }

  void _updateStagedVariantsPricingFromDefaults() {
    final costCents = _defaultCostCents;
    final retailCents = _defaultRetailCents;

    for (final v in _stagedVariants) {
      if (!v.isCostOverridden) {
        v.costPriceCents = costCents;
        v.costController.text = (costCents / 100).toStringAsFixed(2);
      }
      if (!v.isRetailOverridden) {
        v.retailPriceCents = retailCents;
        v.retailController.text = (retailCents / 100).toStringAsFixed(2);
      }
    }
  }

  /// Resets ALL variants to current default pricing, optionally after user
  /// confirmation when any overrides exist.
  Future<void> _applyDefaultsToAllVariants({bool skipConfirm = false}) async {
    final overrideCount = _stagedVariants
        .where((v) => v.isCostOverridden || v.isRetailOverridden)
        .length;

    if (overrideCount > 0 && !skipConfirm) {
      final priceLabel = overrideCount == 1
          ? '1 custom variant price'
          : '$overrideCount custom variant prices';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Apply Defaults to All Variants',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: Text(
            'This will overwrite $priceLabel. Continue?',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF4B5563),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFB45309),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Continue',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final costCents = _defaultCostCents;
    final retailCents = _defaultRetailCents;
    setState(() {
      for (final v in _stagedVariants) {
        v.costPriceCents = costCents;
        v.costController.text = (costCents / 100).toStringAsFixed(2);
        v.isCostOverridden = false;
        v.retailPriceCents = retailCents;
        v.retailController.text = (retailCents / 100).toStringAsFixed(2);
        v.isRetailOverridden = false;
      }
    });
  }

  void _onSkuFocusChanged() {
    if (!_skuFocusNode.hasFocus) {
      _skuDebounceTimer?.cancel();
      _handleBaseSkuCascade();
    }
  }

  void _onSkuControllerChanged() {
    _skuDebounceTimer?.cancel();
    _skuDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        _handleBaseSkuCascade();
      }
    });
  }

  Future<void> _handleBaseSkuCascade({bool forceAll = false}) async {
    final rawBase = _skuController.text.trim();
    if (rawBase.isEmpty) return;

    final cleanBase = SkuGeneratorService.normalizeBaseSku(rawBase);
    if (!forceAll && cleanBase == _lastCascadedBaseSku) {
      return;
    }

    // Safety check for existing products with saved variants (Requirement 14)
    final isExistingSavedProduct =
        (_savedProductId != null && _savedProductId!.isNotEmpty) ||
        (widget.initialProductId != null &&
            widget.initialProductId!.isNotEmpty);
    if (isExistingSavedProduct &&
        _lastCascadedBaseSku.isNotEmpty &&
        cleanBase != _lastCascadedBaseSku &&
        _stagedVariants.any((v) => v.isEnabled)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Update Variant SKUs?',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
            ),
          ),
          content: Text(
            'Changing the base SKU will update the SKUs of all variants for this product. '
            'Existing sales history and ledger entries will retain their historical records. '
            'Do you wish to continue?',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: const Color(0xFF4B5563),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFB45309),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Update All',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

      if (confirmed != true) {
        if (_skuController.text != _lastCascadedBaseSku) {
          _skuController.text = _lastCascadedBaseSku;
        }
        return;
      }
    }

    _cascadeBaseSkuToVariants(forceAll: forceAll);
  }

  void _cascadeBaseSkuToVariants({bool forceAll = false}) {
    final rawBase = _skuController.text.trim();
    if (rawBase.isEmpty) return;
    final cleanBase = SkuGeneratorService.normalizeBaseSku(rawBase);
    if (cleanBase.isEmpty) return;

    if (_skuController.text != cleanBase) {
      final currentPos = _skuController.selection.baseOffset;
      _skuController.value = _skuController.value.copyWith(
        text: cleanBase,
        selection: TextSelection.collapsed(
          offset: currentPos.clamp(0, cleanBase.length),
        ),
      );
    }
    _lastCascadedBaseSku = cleanBase;

    if (_stagedVariants.isEmpty) return;

    setState(() {
      for (final v in _stagedVariants) {
        // Preserve manual overrides unless explicitly forced (Requirement 11)
        if (v.isSkuManuallyOverridden && !forceAll) {
          continue;
        }

        final newSku = SkuGeneratorService.generateVariantSku(
          baseSku: cleanBase,
          color: v.color,
          size: v.size,
          otherOptions: v.material,
        );

        v.sku = newSku;
        if (forceAll) {
          v.isSkuManuallyOverridden = false;
        }
        v.syncControllers();
      }
    });
  }

  Set<String> get _duplicateSkusInProduct {
    final counts = <String, int>{};
    for (final v in _stagedVariants.where(
      (v) => v.isEnabled && v.sku.trim().isNotEmpty,
    )) {
      final s = v.sku.trim().toUpperCase();
      counts[s] = (counts[s] ?? 0) + 1;
    }
    return counts.entries.where((e) => e.value > 1).map((e) => e.key).toSet();
  }

  bool _matchesProviderBusiness(
    String? providerBusinessId,
    String? expectedBusinessId,
  ) {
    if (expectedBusinessId != null && expectedBusinessId.isNotEmpty) {
      return providerBusinessId == expectedBusinessId;
    }
    return true;
  }

  void _onBrandProviderChanged() {
    if (!mounted) return;
    if (!_matchesProviderBusiness(
      _brandProvider.currentBusinessId,
      _effectiveBusinessId,
    )) {
      return;
    }
    setState(() {
      _brands = _brandProvider.brands;
      _isLoadingBrands = _brandProvider.isLoading;
      if (_selectedBrandId != null &&
          !_brands.any((b) => b.id == _selectedBrandId)) {
        _selectedBrandId = null;
        _selectedBrand = null;
      }
    });
  }

  void _onCategoryProviderChanged() {
    if (!mounted) return;
    if (!_matchesProviderBusiness(
      _categoryProvider.currentBusinessId,
      _effectiveBusinessId,
    )) {
      return;
    }
    setState(() {
      _categories = _categoryProvider.categories;
      _isLoadingCategories = _categoryProvider.isLoading;
      if (_selectedCategoryId != null &&
          !_categories.any((c) => c.id == _selectedCategoryId)) {
        _selectedCategoryId = null;
        _selectedCategory = null;
      }
    });
  }

  Future<void> _loadBrands() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    try {
      final list = await _brandProvider.loadBrands(
        businessId: businessId,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId ||
          !_matchesProviderBusiness(
            _brandProvider.currentBusinessId,
            businessId,
          )) {
        return;
      }
      setState(() {
        _brands = list;
        _isLoadingBrands = false;
        if (_selectedBrandId != null &&
            !_brands.any((b) => b.id == _selectedBrandId)) {
          _selectedBrandId = null;
          _selectedBrand = null;
        }
      });
    } catch (_) {
      if (mounted &&
          businessGeneration == _businessContextGeneration &&
          businessId == _effectiveBusinessId) {
        setState(() => _isLoadingBrands = false);
      }
    }
  }

  Future<void> _loadCategories() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    try {
      final list = await _categoryProvider.loadCategories(
        businessId: businessId,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId ||
          !_matchesProviderBusiness(
            _categoryProvider.currentBusinessId,
            businessId,
          )) {
        return;
      }
      setState(() {
        _categories = list;
        _isLoadingCategories = false;
        if (_selectedCategoryId != null &&
            !_categories.any((c) => c.id == _selectedCategoryId)) {
          _selectedCategoryId = null;
          _selectedCategory = null;
        }
      });
    } catch (_) {
      if (mounted &&
          businessGeneration == _businessContextGeneration &&
          businessId == _effectiveBusinessId) {
        setState(() => _isLoadingCategories = false);
      }
    }
  }

  void _onCollectionProviderChanged() {
    if (!mounted) return;
    if (!_matchesProviderBusiness(
      _collectionProvider.currentBusinessId,
      _effectiveBusinessId,
    )) {
      return;
    }
    setState(() {
      _collections = _collectionProvider.collections;
      _isLoadingCollections = _collectionProvider.isLoading;
      if (_selectedCollectionId != null &&
          !_collections.any((c) => c.id == _selectedCollectionId)) {
        _selectedCollectionId = null;
        _selectedCollection = null;
      }
    });
  }

  Future<void> _loadCollections() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    try {
      final list = await _collectionProvider.loadCollections(
        businessId: businessId,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId ||
          !_matchesProviderBusiness(
            _collectionProvider.currentBusinessId,
            businessId,
          )) {
        return;
      }
      setState(() {
        _collections = list;
        _isLoadingCollections = false;
        if (_selectedCollectionId != null &&
            !_collections.any((c) => c.id == _selectedCollectionId)) {
          _selectedCollectionId = null;
          _selectedCollection = null;
        }
      });
    } catch (_) {
      if (mounted &&
          businessGeneration == _businessContextGeneration &&
          businessId == _effectiveBusinessId) {
        setState(() => _isLoadingCollections = false);
      }
    }
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  Future<void> _loadSuppliers() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    setState(() => _isLoadingSuppliers = true);
    try {
      final list = await _supplierRepository.getSuppliers(
        businessId: businessId,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      setState(() {
        _suppliers = list;
        _isLoadingSuppliers = false;
        if (_selectedSupplierId != null) {
          final matched = _suppliers
              .where((s) => s.id == _selectedSupplierId)
              .firstOrNull;
          if (matched != null) {
            _selectedSupplier = matched.name;
          } else {
            _selectedSupplierId = null;
            _selectedSupplier = null;
          }
        } else if (_selectedSupplier != null) {
          final matched = _suppliers
              .where((s) => s.name == _selectedSupplier)
              .firstOrNull;
          if (matched != null) {
            _selectedSupplierId = matched.id;
          }
        }
      });
    } catch (_) {
      if (mounted &&
          businessGeneration == _businessContextGeneration &&
          businessId == _effectiveBusinessId) {
        setState(() => _isLoadingSuppliers = false);
      }
    }
  }

  Future<void> _loadLocations() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    setState(() {
      _isLoadingLocations = true;
      _locationError = null;
    });

    try {
      final locs = await _locationRepository.getLocations(
        businessId: businessId,
        onlyActive: true,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      setState(() {
        _locations = locs;
        _isLoadingLocations = false;
        if (locs.length == 1) {
          _selectedLocationId = locs.first.id;
          _selectedLocationName = locs.first.name;
        } else if (_selectedLocationId != null &&
            !locs.any((l) => l.id == _selectedLocationId)) {
          _selectedLocationId = null;
          _selectedLocationName = null;
        }
      });
    } catch (_) {
        if (mounted &&
          businessGeneration == _businessContextGeneration &&
          businessId == _effectiveBusinessId) {
        setState(() {
          _isLoadingLocations = false;
        });
      }
    }
  }

  Future<void> _loadVariantOptionValues() async {
    final bizId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    if (bizId == null || bizId.isEmpty) return;

    try {
      final colors = await VariantOptionRepository.instance.getOptionValues(
        businessId: bizId,
        optionType: 'color',
      );
      final sizes = await VariantOptionRepository.instance.getOptionValues(
        businessId: bizId,
        optionType: 'size',
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          bizId != _effectiveBusinessId) {
        return;
      }
      setState(() {
        _loadedColorOptionValues = colors;
        final fetchedColorNames = colors.map((c) => c.value).toList();
        for (final c in _availableColors) {
          if (!fetchedColorNames.contains(c)) {
            fetchedColorNames.add(c);
          }
        }
        _availableColors = fetchedColorNames;

        final fetchedSizeNames = sizes.map((s) => s.value).toList();
        for (final s in _availableSizes) {
          if (!fetchedSizeNames.contains(s)) {
            fetchedSizeNames.add(s);
          }
        }
        _availableSizes = fetchedSizeNames;
      });
    } catch (e) {
      debugPrint('[CreateNewProductView] Failed to load variant options: $e');
    }
  }

  Future<void> _addCustomColor(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final bizId =
        widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;

    for (final part in trimmed.split(',')) {
      final formatted = VariantOptionValue.formatDisplay(part);
      if (formatted.isEmpty) continue;
      final normalized = VariantOptionValue.normalize(formatted);

      final existing = _availableColors
          .where((c) => VariantOptionValue.normalize(c) == normalized)
          .firstOrNull;

      final colorToAdd = existing ?? formatted;

      setState(() {
        if (!_availableColors.contains(colorToAdd)) {
          _availableColors.add(colorToAdd);
        }
        if (!_generatorColors.contains(colorToAdd)) {
          _generatorColors.add(colorToAdd);
        }
        _customColorController.clear();
      });

      if (bizId != null && bizId.isNotEmpty) {
        try {
          final saved = await VariantOptionRepository.instance.saveOptionValue(
            businessId: bizId,
            optionType: 'color',
            rawValue: colorToAdd,
          );
          if (mounted) {
            setState(() {
              if (!_loadedColorOptionValues.any((v) => v.id == saved.id)) {
                _loadedColorOptionValues.add(saved);
              }
              if (!_availableColors.contains(saved.value)) {
                _availableColors.add(saved.value);
              }
            });
          }
        } catch (e) {
          debugPrint(
            '[CreateNewProductView] Failed to persist custom color "$colorToAdd": $e',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'We couldn\'t save "$colorToAdd". Please try again.',
                ),
                backgroundColor: const Color(0xFFDC2626),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _addCustomSize(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final bizId =
        widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;

    for (final part in trimmed.split(',')) {
      final formatted = VariantOptionValue.formatDisplay(part);
      if (formatted.isEmpty) continue;
      final normalized = VariantOptionValue.normalize(formatted);

      final existing = _availableSizes
          .where((s) => VariantOptionValue.normalize(s) == normalized)
          .firstOrNull;

      final sizeToAdd = existing ?? formatted;

      setState(() {
        if (!_availableSizes.contains(sizeToAdd)) {
          _availableSizes.add(sizeToAdd);
        }
        if (!_generatorSizes.contains(sizeToAdd)) {
          _generatorSizes.add(sizeToAdd);
        }
        _customSizeController.clear();
      });

      if (bizId != null && bizId.isNotEmpty) {
        try {
          final saved = await VariantOptionRepository.instance.saveOptionValue(
            businessId: bizId,
            optionType: 'size',
            rawValue: sizeToAdd,
          );
          if (mounted && !_availableSizes.contains(saved.value)) {
            setState(() {
              _availableSizes.add(saved.value);
            });
          }
        } catch (e) {
          debugPrint(
            '[CreateNewProductView] Failed to persist custom size "$sizeToAdd": $e',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'We couldn\'t save "$sizeToAdd". Please try again.',
                ),
                backgroundColor: const Color(0xFFDC2626),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _loadInitialProductData() async {
    final pid = widget.initialProductId;
    if (pid == null || pid.isEmpty) return;
    final loadGeneration = ++_productDataLoadGeneration;
    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;

    try {
      final details = await _productRepository.getProductDetails(
        pid,
        businessId: businessId,
      );
      if (!mounted ||
          loadGeneration != _productDataLoadGeneration ||
          formGeneration != _formContextGeneration ||
          widget.initialProductId != pid ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (details != null) {
        final prod = details['product'] as Product?;
        final variants = (details['variants'] as List<ProductVariant>?) ?? [];
        final mediaList = (details['media'] as List<ProductImageItem>?) ?? [];

        if (prod != null) {
          _nameController.text = prod.name;
          _descriptionController.text = prod.description ?? '';
          _selectedBrandId = prod.brandId;
          _selectedCategoryId = prod.categoryId;
          _selectedCollectionId = prod.collectionId;
          _selectedSupplierId = prod.supplierId;
          _selectedTaxCategory = prod.taxCategory;
          _tags.clear();
          _tags.addAll(ProductRepository.normalizeTags(prod.tags));
          _trackStockLevels = prod.trackStockLevels;
          if (prod.lowStockThreshold != null) {
            _reorderPointController.text = prod.lowStockThreshold.toString();
          }
        }

        if (variants.isNotEmpty) {
          final v = variants.first;
          _skuController.text = v.sku;
          _barcodeController.text = v.barcode ?? '';
          if (v.costPriceCents > 0) {
            _costPriceController.text = (v.costPriceCents / 100)
                .toStringAsFixed(2);
          }
          if (v.retailPriceCents > 0) {
            _retailPriceController.text = (v.retailPriceCents / 100)
                .toStringAsFixed(2);
          }

          if (variants.length > 1 ||
              (v.color != null && v.color!.isNotEmpty) ||
              (v.size != null && v.size!.isNotEmpty)) {
            _hasVariants = true;
            _stagedVariants.clear();
            _generatorColors.clear();
            _generatorSizes.clear();
            for (final item in variants) {
              if (item.color != null && item.color!.trim().isNotEmpty) {
                final col = item.color!.trim();
                if (!_generatorColors.contains(col)) {
                  _generatorColors.add(col);
                }
                if (!_availableColors.contains(col)) {
                  _availableColors.add(col);
                }
              }
              if (item.size != null && item.size!.trim().isNotEmpty) {
                final sz = item.size!.trim();
                if (!_generatorSizes.contains(sz)) {
                  _generatorSizes.add(sz);
                }
                if (!_availableSizes.contains(sz)) {
                  _availableSizes.add(sz);
                }
              }
              final staged = StagedVariantItem(
                id: item.id,
                sku: item.sku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                openingStock: 0,
                status: item.status,
                isEnabled: item.status != 'archived',
              );
              _stagedVariants.add(staged);
            }
          }
        }

        if (mediaList.isNotEmpty) {
          _images.clear();
          _images.addAll(mediaList);
        } else {
          final fallback = ProductMediaRepository.instance.getMediaForProduct(
            pid,
            businessId: businessId,
          );
          if (fallback.isNotEmpty) {
            _images.clear();
            _images.addAll(fallback);
          }
        }

        setState(() {
          _lastSavedSnapshot = _takeFormSnapshot();
        });
      }
    } catch (e) {
      debugPrint('[CreateNewProductView] Error loading initial product: $e');
    }
  }

  Map<String, dynamic> _takeFormSnapshot() {
    return {
      'name': _nameController.text.trim(),
      'description': _descriptionController.text.trim(),
      'cost': _costPriceController.text.trim(),
      'retail': _retailPriceController.text.trim(),
      'sku': _skuController.text.trim(),
      'barcode': _barcodeController.text.trim(),
      'brandId': _selectedBrandId ?? _selectedBrand,
      'categoryId': _selectedCategoryId ?? _selectedCategory,
      'collectionId': _selectedCollectionId ?? _selectedCollection,
      'supplierId': _selectedSupplierId ?? _selectedSupplier,
      'taxCategory': _selectedTaxCategory,
      'imagesCount': _images.length,
      'tags': List<String>.from(_tags),
      'trackStock': _trackStockLevels,
      'locationId': _selectedLocationId,
      'openingStock': _openingStockController.text.trim(),
      'reorderPoint': _reorderPointController.text.trim(),
    };
  }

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

  bool get _hasUnsavedWork {
    if (_isFormBlank) {
      return false;
    }
    if (_lastSavedSnapshot != null) {
      final current = _takeFormSnapshot();
      for (final key in current.keys) {
        if (key == 'tags') {
          final curTags = current[key] as List<String>;
          final snapTags =
              (_lastSavedSnapshot![key] as List?)
                  ?.map((t) => t.toString())
                  .toList() ??
              [];
          if (curTags.length != snapTags.length) return true;
          for (int i = 0; i < curTags.length; i++) {
            if (curTags[i] != snapTags[i]) return true;
          }
          continue;
        }
        if (current[key] != _lastSavedSnapshot![key]) {
          return true;
        }
      }
      return false;
    }
    return true;
  }

  Future<void> _handleSaveDraft() async {
    if (_isSavingDraft || _isPublishing) return;

    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() => _nameError = 'Enter a product name.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a product name to save draft.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final costStr = _costPriceController.text.replaceAll(',', '').trim();
    final retailStr = _retailPriceController.text.replaceAll(',', '').trim();
    final costVal = costStr.isNotEmpty ? double.tryParse(costStr) : null;
    final retailVal = retailStr.isNotEmpty ? double.tryParse(retailStr) : null;

    if (costVal != null && costVal < 0) {
      setState(() => _pricingError = 'Unit cost cannot be negative.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unit cost cannot be negative.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (retailVal != null && retailVal < 0) {
      setState(() => _pricingError = 'Selling price cannot be negative.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selling price cannot be negative.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_isSavingDraft || _isPublishing) return;

    final operationGeneration = _formContextGeneration;
    final operationBusinessId = _effectiveBusinessId;
    final operationProductId = _savedProductId;
    final operationLocationId = _selectedLocationId;
    final operationStartTime = DateTime.now().toUtc();
    setState(() {
      _isSavingDraft = true;
      _nameError = null;
      _pricingError = null;
    });

    try {
      final costCents = costVal != null ? (costVal * 100).round() : 0;
      final retailCents = retailVal != null ? (retailVal * 100).round() : 0;
      final normalizedTags = ProductRepository.normalizeTags(_tags);

      String? draftSupplierId = _selectedSupplierId;
      if (draftSupplierId != null && !_uuidRegex.hasMatch(draftSupplierId)) {
        draftSupplierId = null;
      }

      final activeColorIds = _generatorColors
          .map((c) => _getColorOptionId(c))
          .whereType<String>()
          .toSet();
      final imagesToPersist = _images.where((img) {
        if (img.colorOptionValueId == null) return true;
        return activeColorIds.contains(img.colorOptionValueId);
      }).toList();

      final saved = await _productRepository.saveDraft(
        productId: operationProductId,
        businessId: operationBusinessId,
        name: trimmedName,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        brandId: _selectedBrandId ?? _selectedBrand,
        categoryId: _selectedCategoryId ?? _selectedCategory,
        collectionId: _selectedCollectionId ?? _selectedCollection,
        supplierId: draftSupplierId,
        taxCategory: _selectedTaxCategory,
        tags: normalizedTags,
        costPriceCents: costCents,
        retailPriceCents: retailCents,
        sku: _skuController.text.trim().isEmpty
            ? null
            : _skuController.text.trim(),
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        trackStockLevels: _trackStockLevels,
        locationId: operationLocationId,
        lowStockThreshold: int.tryParse(_reorderPointController.text.trim()),
        images: imagesToPersist,
        onImageUploadStarted: (image) => _onImageUploadStarted(
          image: image,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
        onImageUploadCompleted: (stagedImage, savedImage) =>
            _onImageUploadCompleted(
          stagedImage: stagedImage,
          savedImage: savedImage,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
      );
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }

      // Reconcile staged variants if any
      if (_hasVariants && _stagedVariants.isNotEmpty) {
        try {
          final existing = await _productRepository.getProductVariants(
            saved.id,
          );
          final remainingExisting = List<ProductVariant>.from(existing);

          for (final item in _stagedVariants) {
            final trimmedItemSku = item.sku.trim();
            ProductVariant? match;
            if (item.id.isNotEmpty) {
              match = remainingExisting.firstWhereOrNull(
                (v) => v.id == item.id,
              );
            }
            if (trimmedItemSku.isNotEmpty) {
              match ??= remainingExisting.firstWhereOrNull(
                (v) =>
                    v.sku.trim().toLowerCase() == trimmedItemSku.toLowerCase(),
              );
            }
            if (match == null && item.color != null && item.size != null) {
              match = remainingExisting.firstWhereOrNull(
                (v) =>
                    v.color?.toLowerCase() == item.color?.toLowerCase() &&
                    v.size?.toLowerCase() == item.size?.toLowerCase(),
              );
            }

            if (match != null) {
              remainingExisting.remove(match);
              item.id = match.id;
              await _productRepository.updateVariant(
                variantId: match.id,
                productId: saved.id,
                businessId: operationBusinessId,
                sku: trimmedItemSku.isNotEmpty ? trimmedItemSku : match.sku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                status: item.status,
              );
            } else if (trimmedItemSku.isNotEmpty) {
              final created = await _productRepository.createVariant(
                productId: saved.id,
                businessId: operationBusinessId,
                sku: trimmedItemSku,
                color: item.color,
                size: item.size,
                material: item.material,
                costPriceCents: item.costPriceCents,
                retailPriceCents: item.retailPriceCents,
                status: item.status,
                locationId: operationLocationId,
                initialStock: _trackStockLevels ? item.openingStock : 0,
              );
              item.id = created.id;
            }
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('CreateNewProductView', 'Handled exception in operation', error, stackTrace);
        }
      }

      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;

      setState(() {
        _savedProductId = saved.id;
        _tags.clear();
        _tags.addAll(saved.tags.isNotEmpty ? saved.tags : normalizedTags);
        _lastSavedSnapshot = _takeFormSnapshot();
        _isSavingDraft = false;
      });

      _loadMostUsedTags();

      if (widget.onDraftSaved != null) {
        widget.onDraftSaved!(saved);
      }
      if (widget.onSaveDraft != null) {
        widget.onSaveDraft!();
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Draft saved'),
          backgroundColor: Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on OptimisticLockException catch (ole) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isSavingDraft = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ole.message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Refresh',
            textColor: Colors.white,
            onPressed: _loadInitialProductData,
          ),
        ),
      );
    } on TimeoutException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: false,
        operationStartTime: operationStartTime,
      );
    } on SocketException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: false,
        operationStartTime: operationStartTime,
      );
    } on PostgrestException catch (pe) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isSavingDraft = false);
      debugPrint(
        '[CreateNewProductView.saveDraft] PostgrestException: code=${pe.code}, message=${pe.message}, details=${pe.details}',
      );
      final isDuplicate =
          pe.code == '23505' ||
          pe.message.contains('products_business_id_name_key') ||
          (pe.details?.toString().contains('products_business_id_name_key') ??
              false);
      if (isDuplicate) {
        setState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  _showPossibleMatchReviewDialog(match);
                }
              },
            ),
          ),
        );
        return;
      }
      final isUuidError = pe.code == '22P02' || pe.message.contains('uuid');
      final errorMsg = isUuidError
          ? 'Select a valid supplier.'
          : "We couldn't save this product. Please review the highlighted fields and try again.";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isSavingDraft = false);
      if (e is ProductMediaUploadException) {
        _onImageUploadFailed(
          error: e,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        );
        return;
      }
      debugPrint('[CreateNewProductView.saveDraft] Error: $e');
      final str = e.toString();
      if (str.contains('SocketException') ||
          str.contains('TimeoutException') ||
          str.contains('ClientException')) {
        await _handleUncertainSave(
          operationGeneration: operationGeneration,
          operationBusinessId: operationBusinessId,
          operationProductId: operationProductId,
          trimmedName: trimmedName,
          isPublish: false,
          operationStartTime: operationStartTime,
        );
        return;
      }
      if (str.contains('23505') ||
          str.contains('products_business_id_name_key')) {
        setState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  _showPossibleMatchReviewDialog(match);
                }
              },
            ),
          ),
        );
        return;
      }
      final raw = e
          .toString()
          .replaceAll('Exception: ', '')
          .replaceAll('ArgumentError: ', '');
      final isTechnical =
          raw.contains('PostgrestException') ||
          raw.contains('22P02');
      final errorMsg = isTechnical
          ? "We couldn't save this product. Please review the highlighted fields and try again."
          : raw;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<bool> _tryReconcileCommittedProduct({
    required int operationGeneration,
    required String? operationBusinessId,
    required String? operationProductId,
    required String trimmedName,
    DateTime? operationStartTime,
  }) async {
    // Only authoritatively reconcile when we have a trustworthy, durable per-record identifier
    if (operationProductId == null) {
      return false;
    }
    try {
      final matched = await _productRepository.getProduct(
        operationProductId,
        businessId: operationBusinessId,
      );

      if (matched != null && matched.name == trimmedName) {
        if (!_isCurrentFormOperation(
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        )) {
          return false;
        }
        if (!mounted) return false;
        setState(() {
          _savedProductId = matched.id;
          _lastSavedSnapshot = _takeFormSnapshot();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Save confirmed after network recovery.'),
            backgroundColor: Color(0xFF15803D),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return true;
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('CreateNewProductView', 'Handled exception in SnackBar', error, stackTrace);
    }
    return false;
  }

  Future<void> _handleUncertainSave({
    required int operationGeneration,
    required String? operationBusinessId,
    required String? operationProductId,
    required String trimmedName,
    required bool isPublish,
    DateTime? operationStartTime,
  }) async {
    if (!_isCurrentFormOperation(
      generation: operationGeneration,
      businessId: operationBusinessId,
      productId: operationProductId,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _isSavingDraft = false;
      _isPublishing = false;
    });

    if (operationProductId != null) {
      final reconciled = await _tryReconcileCommittedProduct(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        operationStartTime: operationStartTime,
      );
      if (reconciled) return;
    }

    if (!mounted) return;

    // When operationProductId is null, check if a product with the same name exists
    Product? possibleMatch;
    if (operationProductId == null) {
      try {
        possibleMatch = await _productRepository.findProductByName(
          trimmedName,
          businessId: operationBusinessId,
        );
      } catch (error, stackTrace) {
        AppLogger.swallowed('CreateNewProductView', 'Handled exception in _tryReconcileCommittedProduct', error, stackTrace);
      }
    }

    if (!_isCurrentFormOperation(
      generation: operationGeneration,
      businessId: operationBusinessId,
      productId: operationProductId,
    )) {
      return;
    }
    if (!mounted) return;

    if (possibleMatch != null) {
      // Truthful uncertain state: do NOT auto-adopt without durable unique operation ID
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
          ),
          backgroundColor: const Color(0xFFB45309),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Review',
            textColor: Colors.white,
            onPressed: () {
              _showPossibleMatchReviewDialog(possibleMatch!);
            },
          ),
        ),
      );
      return;
    }

    // No existing product in DB: general network interruption
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Save outcome uncertain due to network interruption. Your form inputs are preserved.',
        ),
        backgroundColor: const Color(0xFFB45309),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Retry',
          textColor: Colors.white,
          onPressed: () {
            if (isPublish) {
              _handlePublishProduct();
            } else {
              _handleSaveDraft();
            }
          },
        ),
      ),
    );
  }

  @visibleForTesting
  String? get savedProductId => _savedProductId;

  @visibleForTesting
  Future<void> testShowPossibleMatchReviewDialog(Product match) =>
      _showPossibleMatchReviewDialog(match);

  Future<void> _showPossibleMatchReviewDialog(Product match) async {
    if (!mounted) return;
    if (match.businessId != _effectiveBusinessId) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.help_outline_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Possible Matching Product',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A product named "${match.name}" exists in your business catalog. Because the network response was interrupted during save, this record may have been created by another user or in a separate session. It has NOT been adopted as the current form\'s saved product.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: const Color(0xFF4B5563),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            match.name,
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: match.status == 'active'
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            match.status.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: match.status == 'active'
                                  ? const Color(0xFF166534)
                                  : const Color(0xFF4B5563),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Product ID: ${match.id}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    if (match.createdAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Created: ${match.createdAt!.toLocal().toString().split('.').first}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                    if (match.description != null && match.description!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Description: ${match.description}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF4B5563),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'All your entered form values, staged variants, and photos remain safely preserved. Return to your form to review or rename your product.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6B7280),
                  fontStyle: FontStyle.italic,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              elevation: 0,
            ),
            child: Text(
              'Return to Form',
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

  Future<void> _handlePublishProduct() async {
    if (_isSavingDraft || _isPublishing) return;

    final trimmedName = _nameController.text.trim();
    final missingName = trimmedName.isEmpty;
    final missingBrand = _selectedBrandId == null && _selectedBrand == null;
    final missingCategory =
        _selectedCategoryId == null && _selectedCategory == null;
    final missingSupplier =
        _selectedSupplierId == null && _selectedSupplier == null;
    final missingTax =
        _selectedTaxCategory == null || _selectedTaxCategory!.trim().isEmpty;
    final missingLocation =
        _trackStockLevels &&
        (_selectedLocationId == null || _locations.isEmpty);

    final costStr = _costPriceController.text.replaceAll(',', '').trim();
    final retailStr = _retailPriceController.text.replaceAll(',', '').trim();
    final costVal = double.tryParse(costStr);
    final retailVal = double.tryParse(retailStr);

    final invalidCost = costVal == null || costVal < 0;
    final invalidRetail = retailVal == null || retailVal <= 0;

    final trimmedSku = _skuController.text.trim();
    final missingSku = trimmedSku.isEmpty;

    // Build human-readable validation error list
    final errors = <String>[];
    if (missingName) errors.add('Product name is required');
    if (missingBrand) errors.add('Brand is required');
    if (missingCategory) errors.add('Category is required');
    if (missingSupplier) errors.add('Primary Supplier is required');
    if (missingTax) errors.add('Tax category is required');
    if (invalidRetail) errors.add('Selling price must be greater than 0');
    if (invalidCost) errors.add('Unit cost cannot be negative');
    if (missingSku)
      errors.add('System SKU is required — enter one or click Auto-generate');
    if (missingLocation) {
      errors.add(
        _locations.isEmpty
            ? 'Create a stock location before publishing'
            : 'Opening Stock Location is required',
      );
    }

    setState(() {
      _hasAttemptedPublish = true;
      _validationErrors = errors;
      _nameError = missingName ? 'Enter a product name.' : null;
      _brandError = missingBrand ? 'Select a brand.' : null;
      _categoryError = missingCategory ? 'Select a category.' : null;
      _supplierError = missingSupplier ? 'Select a valid supplier.' : null;
      _taxCategoryError = missingTax ? 'Select a tax category.' : null;
      _locationError = missingLocation
          ? (_locations.isEmpty
                ? 'Create a location before adding stock.'
                : 'Select a stock location.')
          : null;
      _pricingError = invalidRetail
          ? 'Enter a selling price greater than 0.'
          : (invalidCost ? 'Unit cost cannot be negative.' : null);
      _skuError = missingSku
          ? 'Enter a System SKU or click Auto-generate.'
          : null;
    });

    if (errors.isNotEmpty) {
      // Scroll to the validation summary panel at the top of the form
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _validationSummaryKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeInOut,
            alignment: 0.0,
          );
        }
      });
      return;
    }

    // All required fields are valid — clear the validation summary
    if (_validationErrors.isNotEmpty) {
      setState(() => _validationErrors = []);
    }

    // costVal and retailVal are guaranteed non-null here (validated above)
    final cost = costVal!;
    final retail = retailVal!;

    if (retail < cost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Warning: Selling price is below unit cost.'),
          backgroundColor: Color(0xFFB45309),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    int openingStock = 0;
    if (_trackStockLevels) {
      final stockStr = _openingStockController.text.trim();
      if (stockStr.isNotEmpty) {
        final parsed = int.tryParse(stockStr);
        if (parsed == null || parsed < 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Opening stock cannot be negative.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        openingStock = parsed;
      }
    }

    final operationGeneration = _formContextGeneration;
    final operationBusinessId = _effectiveBusinessId;
    final operationProductId = _savedProductId;
    final operationLocationId = _selectedLocationId;
    final operationStartTime = DateTime.now().toUtc();
    setState(() => _isPublishing = true);

    try {
      String? resolvedSupplierId = _selectedSupplierId;
      if (resolvedSupplierId == null && _selectedSupplier != null) {
        final match = _suppliers
            .where((s) => s.name == _selectedSupplier)
            .firstOrNull;
        if (match != null) {
          resolvedSupplierId = match.id;
        }
      }

      if (resolvedSupplierId == null ||
          !_uuidRegex.hasMatch(resolvedSupplierId)) {
        setState(() {
          _isPublishing = false;
          _supplierError = 'Select a valid supplier.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Select a valid supplier.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final costCents = (cost * 100).round();
      final retailCents = (retail * 100).round();

      final enabledVariants = _hasVariants
          ? _stagedVariants.where((v) => v.isEnabled).toList()
          : <StagedVariantItem>[];

      // Check variant configurations if variants enabled
      if (_hasVariants) {
        if (enabledVariants.isEmpty) {
          setState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('At least one variant must be enabled to publish.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        final skus = enabledVariants.map((v) => v.sku.trim()).toList();
        if (skus.any((s) => s.isEmpty)) {
          setState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('All variant combinations must have a valid SKU.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (skus.toSet().length != skus.length) {
          setState(() => _isPublishing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Variant combinations contain duplicate SKUs. Ensure each SKU is unique.',
              ),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }

      final firstVar = (_hasVariants && enabledVariants.isNotEmpty)
          ? enabledVariants.first
          : null;
      final effectiveSku = trimmedSku.isNotEmpty
          ? trimmedSku
          : (firstVar?.sku.trim() ?? '');
      final effectiveCostCents = firstVar?.costPriceCents ?? costCents;
      final effectiveRetailCents = firstVar?.retailPriceCents ?? retailCents;
      final effectiveOpeningStock = firstVar != null
          ? (_trackStockLevels ? firstVar.openingStock : 0)
          : openingStock;

      final normalizedTags = ProductRepository.normalizeTags(_tags);

      final activeColorIds = _generatorColors
          .map((c) => _getColorOptionId(c))
          .whereType<String>()
          .toSet();
      final imagesToPersist = _images.where((img) {
        if (img.colorOptionValueId == null) return true;
        return activeColorIds.contains(img.colorOptionValueId);
      }).toList();

      final published = await _productRepository.publishProduct(
        productId: operationProductId,
        businessId: operationBusinessId,
        name: trimmedName,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        brandId: _selectedBrandId ?? _selectedBrand,
        categoryId: _selectedCategoryId ?? _selectedCategory,
        collectionId: _selectedCollectionId ?? _selectedCollection,
        supplierId: resolvedSupplierId,
        taxCategory: _selectedTaxCategory,
        tags: normalizedTags,
        costPriceCents: effectiveCostCents,
        retailPriceCents: effectiveRetailCents,
        sku: effectiveSku,
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        trackStockLevels: _trackStockLevels,
        locationId: operationLocationId,
        locationName: _selectedLocationName,
        openingStock: effectiveOpeningStock,
        lowStockThreshold: int.tryParse(_reorderPointController.text.trim()),
        images: imagesToPersist,
        onImageUploadStarted: (image) => _onImageUploadStarted(
          image: image,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
        onImageUploadCompleted: (stagedImage, savedImage) =>
            _onImageUploadCompleted(
          stagedImage: stagedImage,
          savedImage: savedImage,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        ),
      );
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }

      // If product has variants, update/reconcile variants safely without duplicates
      if (_hasVariants && enabledVariants.isNotEmpty) {
        final existing = await _productRepository.getProductVariants(
          published.id,
        );
        final remainingExisting = List<ProductVariant>.from(existing);

        for (int i = 0; i < enabledVariants.length; i++) {
          final item = enabledVariants[i];
          final trimmedItemSku = item.sku.trim();
          ProductVariant? match;
          if (item.id.isNotEmpty) {
            match = remainingExisting.firstWhereOrNull((v) => v.id == item.id);
          }
          if (trimmedItemSku.isNotEmpty) {
            match ??= remainingExisting.firstWhereOrNull(
              (v) => v.sku.trim().toLowerCase() == trimmedItemSku.toLowerCase(),
            );
          }
          if (match == null && item.color != null && item.size != null) {
            match = remainingExisting.firstWhereOrNull(
              (v) =>
                  v.color?.toLowerCase() == item.color?.toLowerCase() &&
                  v.size?.toLowerCase() == item.size?.toLowerCase(),
            );
          }
          if (match == null && i == 0 && remainingExisting.isNotEmpty) {
            match = remainingExisting.first;
          }

          if (match != null) {
            remainingExisting.remove(match);
            item.id = match.id;
            await _productRepository.updateVariant(
              variantId: match.id,
              productId: published.id,
              businessId: operationBusinessId,
              sku: trimmedItemSku.isNotEmpty ? trimmedItemSku : match.sku,
              color: item.color,
              size: item.size,
              material: item.material,
              costPriceCents: item.costPriceCents,
              retailPriceCents: item.retailPriceCents,
              status: item.status,
            );
          } else {
            final created = await _productRepository.createVariant(
              productId: published.id,
              businessId: operationBusinessId,
              sku: trimmedItemSku,
              color: item.color,
              size: item.size,
              material: item.material,
              costPriceCents: item.costPriceCents,
              retailPriceCents: item.retailPriceCents,
              status: item.status,
              locationId: operationLocationId,
              initialStock: _trackStockLevels ? item.openingStock : 0,
            );
            item.id = created.id;
          }
        }
      }

      InventoryChangeNotifier.instance.notifyInventoryChanged();

      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;

      setState(() {
        _savedProductId = published.id;
        _tags.clear();
        _tags.addAll(
          published.tags.isNotEmpty ? published.tags : normalizedTags,
        );
        _lastSavedSnapshot = _takeFormSnapshot();
        _isPublishing = false;
      });

      _loadMostUsedTags();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Product published'),
          backgroundColor: Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
        ),
      );

      widget.onPublishSuccess?.call(published);

      if (widget.onPublishProduct != null) {
        await widget.onPublishProduct!();
      } else if (Navigator.canPop(context)) {
        Navigator.maybePop(context);
      }
    } on OptimisticLockException catch (ole) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isPublishing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ole.message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Refresh',
            textColor: Colors.white,
            onPressed: _loadInitialProductData,
          ),
        ),
      );
    } on TimeoutException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: true,
        operationStartTime: operationStartTime,
      );
    } on SocketException catch (_) {
      await _handleUncertainSave(
        operationGeneration: operationGeneration,
        operationBusinessId: operationBusinessId,
        operationProductId: operationProductId,
        trimmedName: trimmedName,
        isPublish: true,
        operationStartTime: operationStartTime,
      );
    } on PostgrestException catch (pe) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isPublishing = false);
      debugPrint(
        '[CreateNewProductView.publishProduct] PostgrestException: code=${pe.code}, message=${pe.message}, details=${pe.details}',
      );
      final isDuplicate =
          pe.code == '23505' ||
          pe.message.contains('products_business_id_name_key') ||
          (pe.details?.toString().contains('products_business_id_name_key') ??
              false);
      if (isDuplicate) {
        setState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  _showPossibleMatchReviewDialog(match);
                }
              },
            ),
          ),
        );
        return;
      }
      final isUuidError = pe.code == '22P02' || pe.message.contains('uuid');
      final errorMsg = isUuidError
          ? 'Select a valid supplier.'
          : "We couldn't save this product. Please review the highlighted fields and try again.";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!_isCurrentFormOperation(
        generation: operationGeneration,
        businessId: operationBusinessId,
        productId: operationProductId,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _isPublishing = false);
      if (e is ProductMediaUploadException) {
        _onImageUploadFailed(
          error: e,
          generation: operationGeneration,
          businessId: operationBusinessId,
          productId: operationProductId,
        );
        return;
      }
      debugPrint('[CreateNewProductView.publishProduct] Error: $e');
      final str = e.toString();
      if (str.contains('SocketException') ||
          str.contains('TimeoutException') ||
          str.contains('ClientException')) {
        await _handleUncertainSave(
          operationGeneration: operationGeneration,
          operationBusinessId: operationBusinessId,
          operationProductId: operationProductId,
          trimmedName: trimmedName,
          isPublish: true,
          operationStartTime: operationStartTime,
        );
        return;
      }
      if (str.contains('23505') ||
          str.contains('products_business_id_name_key')) {
        setState(() {
          _nameError =
              'A product named "$trimmedName" already exists. Choose a different product name.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "Your save may have completed, but we couldn't confirm it. Review the existing product before trying again.",
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Review',
              textColor: Colors.white,
              onPressed: () async {
                final match = await _productRepository.findProductByName(
                  trimmedName,
                  businessId: operationBusinessId,
                );
                if (match != null && mounted) {
                  _showPossibleMatchReviewDialog(match);
                }
              },
            ),
          ),
        );
        return;
      }
      final raw = e
          .toString()
          .replaceAll('Exception: ', '')
          .replaceAll('ArgumentError: ', '');
      final isTechnical =
          raw.contains('PostgrestException') ||
          raw.contains('22P02');
      final errorMsg = isTechnical
          ? "We couldn't save this product. Please review the highlighted fields and try again."
          : raw;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickImages() async {
    if (_isPickingImages) return;
    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;
    setState(() => _isPickingImages = true);
    try {
      final picked = await _mediaRepository.pickImages(allowMultiple: true);
      if (!mounted ||
          formGeneration != _formContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (picked.isNotEmpty) {
        setState(() {
          final targetColorId = (_hasVariants && _generatorColors.isNotEmpty)
              ? _selectedMediaTabOptionId
              : null;

          final existingInScope = _images
              .where((img) => img.colorOptionValueId == targetColorId)
              .toList();
          final hasColorPrimaryInScope =
              targetColorId != null &&
              existingInScope.any((img) => img.isColorPrimary);
          final hasProductPrimary = _images.any((img) => img.isPrimary);

          for (int i = 0; i < picked.length; i++) {
            final item = picked[i];
            final shouldBeProductPrimary =
                !hasProductPrimary &&
                ((targetColorId == null && i == 0) ||
                    (_images.isEmpty && i == 0));
            final shouldBeColorPrimary =
                targetColorId != null &&
                !hasColorPrimaryInScope &&
                (existingInScope.isEmpty && i == 0);

            _images.add(
              item.copyWith(
                colorOptionValueId: targetColorId,
                isPrimary: shouldBeProductPrimary,
                isColorPrimary: shouldBeColorPrimary,
                sortOrder: _images.length,
              ),
            );
          }
          final tabItems = _currentTabImages;
          _selectedImageIndex = tabItems.isEmpty ? 0 : tabItems.length - 1;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e
                  .toString()
                  .replaceAll('Exception: ', '')
                  .replaceAll('ArgumentError: ', ''),
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted && formGeneration == _formContextGeneration) {
        setState(() => _isPickingImages = false);
      }
    }
  }

  Future<void> _replaceCurrentImage() async {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty || _isPickingImages) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(currentItem);
    if (globalIndex == -1) return;

    final formGeneration = _formContextGeneration;
    final businessId = _effectiveBusinessId;
    setState(() => _isPickingImages = true);
    try {
      final picked = await _mediaRepository.pickImages(allowMultiple: false);
      if (!mounted ||
          formGeneration != _formContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      if (picked.isNotEmpty) {
        setState(() {
          _images[globalIndex] = picked.first.copyWith(
            colorOptionValueId: currentItem.colorOptionValueId,
            isPrimary: currentItem.isPrimary,
            isColorPrimary: currentItem.isColorPrimary,
            sortOrder: currentItem.sortOrder,
          );
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e
                  .toString()
                  .replaceAll('Exception: ', '')
                  .replaceAll('ArgumentError: ', ''),
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted && formGeneration == _formContextGeneration) {
        setState(() => _isPickingImages = false);
      }
    }
  }

  void _removeCurrentImage() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final itemToRemove = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(itemToRemove);
    if (globalIndex == -1) return;

    setState(() {
      final wasProductPrimary = itemToRemove.isPrimary;
      final wasColorPrimary = itemToRemove.isColorPrimary;
      final colorId = itemToRemove.colorOptionValueId;

      _images.removeAt(globalIndex);

      if (wasProductPrimary) {
        final remainingGeneral = _images
            .where((img) => img.colorOptionValueId == null)
            .toList();
        if (remainingGeneral.isNotEmpty) {
          final idx = _images.indexOf(remainingGeneral.first);
          _images[idx] = remainingGeneral.first.copyWith(isPrimary: true);
        } else if (_images.isNotEmpty) {
          _images[0] = _images[0].copyWith(isPrimary: true);
        }
      }

      if (wasColorPrimary && colorId != null) {
        final remainingColor = _images
            .where((img) => img.colorOptionValueId == colorId)
            .toList();
        if (remainingColor.isNotEmpty) {
          final idx = _images.indexOf(remainingColor.first);
          _images[idx] = remainingColor.first.copyWith(isColorPrimary: true);
        }
      }

      final newTabItems = _currentTabImages;
      if (_selectedImageIndex >= newTabItems.length) {
        _selectedImageIndex = newTabItems.isEmpty ? 0 : newTabItems.length - 1;
      }
    });
  }

  void _setCurrentImageProductPrimary() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];

    setState(() {
      for (int i = 0; i < _images.length; i++) {
        _images[i] = _images[i].copyWith(isPrimary: _images[i] == currentItem);
      }
    });
  }

  void _setCurrentImageColorPrimary() {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final colorId = currentItem.colorOptionValueId;
    if (colorId == null) return;

    setState(() {
      for (int i = 0; i < _images.length; i++) {
        if (_images[i].colorOptionValueId == colorId) {
          _images[i] = _images[i].copyWith(
            isColorPrimary: _images[i] == currentItem,
          );
        }
      }
    });
  }

  void _assignCurrentImageToColor(String? targetColorOptionId) {
    final tabItems = _currentTabImages;
    if (tabItems.isEmpty) return;
    if (_selectedImageIndex >= tabItems.length) return;
    final currentItem = tabItems[_selectedImageIndex];
    final globalIndex = _images.indexOf(currentItem);
    if (globalIndex == -1) return;

    setState(() {
      final hasColorPrimary =
          targetColorOptionId != null &&
          _images.any(
            (img) =>
                img.colorOptionValueId == targetColorOptionId &&
                img.isColorPrimary,
          );

      final hasProductPrimary =
          targetColorOptionId == null &&
          _images.any((img) => img.colorOptionValueId == null && img.isPrimary);

      _images[globalIndex] = currentItem.copyWith(
        colorOptionValueId: targetColorOptionId,
        clearColor: targetColorOptionId == null,
        isColorPrimary: targetColorOptionId != null ? !hasColorPrimary : false,
        isPrimary: targetColorOptionId == null
            ? (!hasProductPrimary || currentItem.isPrimary)
            : currentItem.isPrimary,
      );

      final newTabItems = _currentTabImages;
      if (_selectedImageIndex >= newTabItems.length) {
        _selectedImageIndex = newTabItems.isEmpty ? 0 : newTabItems.length - 1;
      }
    });
  }

  void _generateSku() {
    final generated = SkuGeneratorService.generateBaseSku(
      brandName: _selectedBrand,
      productName: _nameController.text.trim(),
    );
    setState(() {
      _skuController.text = generated;
      if (_skuError != null) _skuError = null;
    });
    _cascadeBaseSkuToVariants(forceAll: false);
  }

  Future<void> _handleBack() async {
    if (_hasUnsavedWork) {
      final shouldLeave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Leave product setup?',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181614),
            ),
          ),
          content: Text(
            'Your unsaved product information will be lost.',
            style: GoogleFonts.inter(
              fontSize: 14,
              color: const Color(0xFF5E574E),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Stay',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                'Leave',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDC2626),
                ),
              ),
            ),
          ],
        ),
      );

      if (shouldLeave != true) {
        return;
      }
    }

    if (!mounted) {
      return;
    }

    if (widget.onBack != null) {
      widget.onBack!.call();
      return;
    }

    if (Navigator.canPop(context)) {
      Navigator.maybePop(context);
    }
  }

  Widget _buildValidationSummary() {
    if (!_hasAttemptedPublish || _validationErrors.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      key: _validationSummaryKey,
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        border: Border.all(color: const Color(0xFFFBBF24), width: 1.2),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFD97706),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  'Complete the following before publishing',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF92400E),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFFDE68A)),
          // Error list
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _validationErrors.map((msg) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Icon(
                          Icons.circle,
                          size: 5,
                          color: Color(0xFFD97706),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          msg,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF78350F),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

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
                        // Left Column
                        Expanded(
                          flex: 60,
                          child: Column(
                            children: [
                              _buildProductInfoCard(),
                              const SizedBox(height: 20),
                              _buildSupplierTaxCard(),
                              const SizedBox(height: 20),
                              _buildVariantsConfigurationCard(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),
                        // Right Column
                        Expanded(
                          flex: 40,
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

  // 1. Sticky Header Wrapper
  Widget _buildStickyHeader() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeInOut,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFDFBF7),
        border: Border(
          bottom: BorderSide(
            color: _isScrolled ? const Color(0xFFE5E7EB) : Colors.transparent,
            width: 1.0,
          ),
        ),
        boxShadow: _isScrolled
            ? [
                BoxShadow(
                  color: const Color(0xFF1F1D1A).withValues(alpha: 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                ),
              ]
            : [],
      ),
      child: _buildHeader(),
    );
  }

  // 1. Header Row
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                label: 'Back to inventory',
                child: Tooltip(
                  message: 'Back to inventory',
                  child: TextButton.icon(
                    onPressed: _handleBack,
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: Text(
                      'Back',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF5E574E),
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _savedProductId != null ? 'Edit Draft' : 'Create New Product',
                style: GoogleFonts.inter(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _savedProductId != null
                    ? 'Update draft details, pricing, and inventory settings.'
                    : 'Add product details, pricing, and inventory settings to your catalog.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              if (_hasAttemptedPublish && _validationErrors.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Some required information is missing. Review the highlighted fields below before publishing.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton(
              key: const Key('create_product_save_draft_button'),
              onPressed: (_isSavingDraft || _isPublishing)
                  ? null
                  : _handleSaveDraft,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1F2937),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFF9FAFB),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: _isSavingDraft
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF181513),
                      ),
                    )
                  : Text(
                      _savedProductId != null ? 'Save Changes' : 'Save Draft',
                    ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              key: const Key('create_product_publish_button'),
              onPressed: (_isSavingDraft || _isPublishing)
                  ? null
                  : _handlePublishProduct,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFF6B7280),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: _isPublishing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Publish Product'),
            ),
          ],
        ),
      ],
    );
  }

  // Card 1: Product Information
  Widget _buildProductInfoCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title
          _buildCardHeader(
            icon: Icons.inventory_2_outlined,
            title: 'Product Information',
            subtitle: 'Basic details about your product.',
          ),
          const SizedBox(height: 20),

          // Product Name
          _buildFieldLabel('Product Name', isRequired: true),
          const SizedBox(height: 6),
          _buildTextInput(
            controller: _nameController,
            hint: 'Enter product title',
            hasError: _nameError != null,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          if (_nameError != null) ...[
            const SizedBox(height: 4),
            Text(
              _nameError!,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Brand, Category, Collection
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Brand', isRequired: true),
                    const SizedBox(height: 6),
                    _buildBrandDropdown(),
                    if (_brandError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _brandError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Category', isRequired: true),
                    const SizedBox(height: 6),
                    _buildCategoryDropdown(),
                    if (_categoryError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _categoryError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Collection'),
                    const SizedBox(height: 6),
                    _buildCollectionDropdown(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Description
          _buildFieldLabel('Description'),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextField(
                  controller: _descriptionController,
                  maxLines: 4,
                  maxLength: 500,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF1F2937),
                    height: 1.4,
                  ),
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.all(12),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 8),
                  child: Text(
                    '${_descriptionController.text.length}/500',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: const Color(0xFF9CA3AF),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Workspace Tags
          _buildFieldLabel('Workspace Tags'),
          const SizedBox(height: 8),

          if (_tags.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in _tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tag,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF374151),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => _removeTag(tag),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),

          if (_availableSuggestions.isNotEmpty) ...[
            if (_tags.isNotEmpty) const SizedBox(height: 12),
            Text(
              'Most used',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final suggestion in _availableSuggestions)
                  _SuggestedTagChip(
                    tag: suggestion,
                    onTap: () => _addTag(suggestion),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 10),
          InkWell(
            onTap: _showAddTagDialog,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: const Color(0xFFD97706),
                  style: BorderStyle.solid,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.add_rounded,
                    size: 14,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Add Tag',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFFB45309),
                      fontWeight: FontWeight.w600,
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

  // Card 2: Supplier & Tax Compliance
  Widget _buildSupplierTaxCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.local_shipping_outlined,
            title: 'Supplier & Tax Compliance',
            subtitle:
                'Link supplier and tax details for seamless purchasing and reporting.',
          ),
          const SizedBox(height: 20),

          // Supplier & Tax Category
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Primary Supplier', isRequired: true),
                    const SizedBox(height: 6),
                    _buildSupplierDropdown(),
                    if (_supplierError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _supplierError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Tax Category', isRequired: true),
                    const SizedBox(height: 6),
                    _buildNullableDropdown(
                      value: _selectedTaxCategory,
                      hint: 'Select tax category',
                      items: const [
                        'Apparel Standard (12% GST)',
                        'Luxury Apparel (18% GST)',
                        'Export Zero-Rated (0% GST)',
                      ],
                      onChanged: (val) {
                        setState(() {
                          _selectedTaxCategory = val;
                          _taxCategoryError = null;
                        });
                      },
                    ),
                    if (_taxCategoryError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _taxCategoryError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Card 3: Product Imagery
  Widget _buildImageUploadStatusBadge(ProductImageItem image) {
    final error = _imageUploadErrors[image.id];
    final isUploading = _uploadingImageIds.contains(image.id);
    final isPersisted =
        image.storagePath?.isNotEmpty == true &&
        image.remoteUrl?.isNotEmpty == true;
    final label = error != null
        ? 'Upload failed'
        : isUploading
        ? 'Uploading'
        : isPersisted
        ? 'Saved'
        : 'Staged';
    final color = error != null
        ? const Color(0xFFB91C1C)
        : isUploading
        ? const Color(0xFF1D4ED8)
        : isPersisted
        ? const Color(0xFF15803D)
        : const Color(0xFF475569);

    return Container(
      key: ValueKey('product_image_status_${image.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildProductImageryCard() {
    final showColorTabs = _hasVariants && _generatorColors.isNotEmpty;
    final currentTabImages = _currentTabImages;
    final hasImages = currentTabImages.isNotEmpty;
    final safeIndex =
        (_selectedImageIndex >= 0 &&
            _selectedImageIndex < currentTabImages.length)
        ? _selectedImageIndex
        : 0;
    final currentImage = hasImages ? currentTabImages[safeIndex] : null;

    final currentTabColorName = _selectedMediaTabOptionId != null
        ? _getColorDisplayName(_selectedMediaTabOptionId)
        : null;

    final generalImages = _images
        .where((img) => img.colorOptionValueId == null)
        .toList();
    final generalCount = generalImages.length;
    final generalPrimary = generalImages
            .where((img) => img.isPrimary)
            .firstOrNull ??
        generalImages.firstOrNull;

    final isColorTab = _selectedMediaTabOptionId != null;
    final isInheritingGeneral = isColorTab && !hasImages && generalCount > 0;

    final effectiveImage = hasImages
        ? currentTabImages[safeIndex]
        : (isInheritingGeneral ? generalPrimary : null);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.photo_library_outlined,
            title: 'Product Imagery',
            subtitle: 'Add high-quality images to showcase your product.',
          ),
          const SizedBox(height: 16),

          // Color Tabs (Requirement 3, 18, 19, 20)
          if (showColorTabs) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // General Tab
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      selected: _selectedMediaTabOptionId == null,
                      backgroundColor: const Color(0xFFF8FAFC),
                      selectedColor: const Color(0xFFFEF3C7),
                      checkmarkColor: const Color(0xFFB45309),
                      side: BorderSide(
                        color: _selectedMediaTabOptionId == null
                            ? const Color(0xFFD97706)
                            : const Color(0xFFE2E8F0),
                        width: _selectedMediaTabOptionId == null ? 1.5 : 1,
                      ),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.dashboard_customize_outlined,
                            size: 14,
                            color: _selectedMediaTabOptionId == null
                                ? const Color(0xFFB45309)
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'General Product Images',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: _selectedMediaTabOptionId == null
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _selectedMediaTabOptionId == null
                                  ? const Color(0xFFB45309)
                                  : const Color(0xFF334155),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedMediaTabOptionId == null
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$generalCount',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: _selectedMediaTabOptionId == null
                                    ? const Color(0xFF92400E)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                      onSelected: (_) {
                        setState(() {
                          _selectedMediaTabOptionId = null;
                          _selectedImageIndex = 0;
                        });
                      },
                    ),
                  ),

                  // Individual Color Tabs
                  for (final color in _generatorColors) ...[
                    Builder(
                      builder: (context) {
                        final colorId = _getColorOptionId(color);
                        final isSelected = _selectedMediaTabOptionId == colorId;
                        final swatch = _getSwatchColor(color);
                        final count = _images
                            .where((img) => img.colorOptionValueId == colorId)
                            .length;
                        final inherits = count == 0 && generalCount > 0;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: isSelected,
                            backgroundColor: Colors.white,
                            selectedColor: const Color(0xFFFEF3C7),
                            checkmarkColor: const Color(0xFFB45309),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFFE2E8F0),
                              width: isSelected ? 1.5 : 1,
                            ),
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (swatch != null) ...[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: swatch,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFF94A3B8),
                                        width: 0.8,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  '$color Images',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: count > 0
                                        ? (isSelected
                                            ? const Color(0xFFFDE68A)
                                            : const Color(0xFFE2E8F0))
                                        : (inherits
                                            ? (isSelected
                                                ? const Color(0xFFDBEAFE)
                                                : const Color(0xFFF1F5F9))
                                            : (isSelected
                                                ? const Color(0xFFFEF3C7)
                                                : const Color(0xFFF8FAFC))),
                                    borderRadius: BorderRadius.circular(10),
                                    border: inherits
                                        ? Border.all(
                                            color: isSelected
                                                ? const Color(0xFF93C5FD)
                                                : const Color(0xFFCBD5E1),
                                            width: 0.8,
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    count > 0
                                        ? '$count'
                                        : (inherits ? 'Inherited' : 'Optional'),
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: count > 0
                                          ? (isSelected
                                              ? const Color(0xFF92400E)
                                              : const Color(0xFF475569))
                                          : (inherits
                                              ? (isSelected
                                                  ? const Color(0xFF1D4ED8)
                                                  : const Color(0xFF475569))
                                              : (isSelected
                                                  ? const Color(0xFFB45309)
                                                  : const Color(0xFF64748B))),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            onSelected: (_) {
                              setState(() {
                                _selectedMediaTabOptionId = colorId;
                                _selectedImageIndex = 0;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Tab Scope Context Banner (Requirements 4, 7, 8)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Icon(
                    _selectedMediaTabOptionId == null
                        ? Icons.photo_library_outlined
                        : (isInheritingGeneral
                            ? Icons.link_rounded
                            : Icons.palette_outlined),
                    size: 15,
                    color: isInheritingGeneral
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (_selectedMediaTabOptionId == null) ...[
                            TextSpan(
                              text: 'General Product Images — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Used across this product unless a color has its own images.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else if (isInheritingGeneral) ...[
                            TextSpan(
                              text: '$currentTabColorName Images (Optional) — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'General product images are currently used for $currentTabColorName. Add a $currentTabColorName-specific image only if you want to override them.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else if (hasImages) ...[
                            TextSpan(
                              text: '$currentTabColorName Images — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Overriding General Product Images for all $currentTabColorName variants.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ] else ...[
                            TextSpan(
                              text: '$currentTabColorName Images (Optional) — ',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Used for all $currentTabColorName variants. If none are added, General Product Images are used.',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ],
                      ),
                      style: GoogleFonts.inter(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Image Gallery & Thumbnails Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Main Image Box
              Expanded(
                child: Container(
                  height: 230,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: effectiveImage == null
                            ? InkWell(
                                onTap: _pickImages,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.add_photo_alternate_outlined,
                                        size: 40,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _selectedMediaTabOptionId == null
                                            ? 'No general images yet'
                                            : 'No $currentTabColorName images yet (Optional)',
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF4B5563),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'PNG, JPG or WEBP up to 10MB',
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          color: const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _selectedMediaTabOptionId == null
                                            ? 'Used across this product unless a color has its own images.'
                                            : 'Used for all $currentTabColorName variants. If none are added, General Product Images are used.',
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          color: const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFD1D5DB),
                                          ),
                                        ),
                                        child: Text(
                                          _selectedMediaTabOptionId == null
                                              ? 'Upload general image'
                                              : 'Upload for $currentTabColorName',
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF374151),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: effectiveImage.bytes != null
                                    ? Image.memory(
                                        effectiveImage.bytes!,
                                        fit: BoxFit.contain,
                                        height: 220,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.checkroom_rounded,
                                                  size: 48,
                                                  color: Color(0xFF9CA3AF),
                                                ),
                                      )
                                    : SafeImage(
                                        source:
                                            effectiveImage.remoteUrl ??
                                            effectiveImage.storagePath,
                                        height: 220,
                                        fit: BoxFit.contain,
                                        fallback: const Icon(
                                          Icons.checkroom_rounded,
                                          size: 48,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                              ),
                      ),
                      if (effectiveImage != null && isInheritingGeneral)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: _buildImageUploadStatusBadge(effectiveImage),
                        ),
                      if (isInheritingGeneral) ...[
                        // Inherited Badge Overlay (Top Left)
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFBFDBFE),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.link_rounded,
                                      size: 12,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Using General Product Image',
                                      style: GoogleFonts.inter(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF1D4ED8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xE6FFFFFF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Text(
                                  'Inherited for $currentTabColorName',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Bottom Note: Visual inheritance only
                        Positioned(
                          bottom: 8,
                          left: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xDD1E293B),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  size: 13,
                                  color: Color(0xFF93C5FD),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Visual fallback only — no duplicate image file or database record.',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (hasImages && currentImage != null) ...[
                        // Context Badges on top-left (Requirement 21)
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (currentImage.isPrimary)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFFDE68A),
                                    ),
                                  ),
                                  child: Text(
                                    '★ Product Primary',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              if (currentImage.isColorPrimary)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEDE9FE),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFDDD6FE),
                                    ),
                                  ),
                                  child: Text(
                                    '★ Color Primary',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6D28D9),
                                    ),
                                  ),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xE6FFFFFF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Text(
                                  _getColorDisplayName(
                                    currentImage.colorOptionValueId,
                                  ),
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Action icons on top-right (Assign to menu + Delete)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildImageUploadStatusBadge(currentImage),
                              const SizedBox(width: 6),
                              // Assign to menu (Requirement 7)
                              if (showColorTabs)
                                Container(
                                  height: 28,
                                  decoration: const BoxDecoration(
                                    color: Color(0xE6FFFFFF),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x14000000),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  child: PopupMenuButton<String?>(
                                    tooltip: 'Assign to color',
                                    icon: const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 16,
                                      color: Color(0xFF4B5563),
                                    ),
                                    padding: EdgeInsets.zero,
                                    onSelected: (val) {
                                      _assignCurrentImageToColor(val);
                                    },
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: null,
                                        child: Text(
                                          'Assign to: General',
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      for (final c in _generatorColors)
                                        PopupMenuItem(
                                          value: _getColorOptionId(c),
                                          child: Text(
                                            'Assign to: $c',
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              const SizedBox(width: 6),

                              // Remove button
                              Tooltip(
                                message: 'Remove image',
                                child: InkWell(
                                  onTap: _removeCurrentImage,
                                  borderRadius: BorderRadius.circular(20),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: const BoxDecoration(
                                      color: Color(0xE6FFFFFF),
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Color(0x14000000),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Thumbnail Strip (Vertical) (Requirement 17, 21)
              Column(
                children: [
                  if (isInheritingGeneral && generalPrimary != null) ...[
                    Tooltip(
                      message: 'General Product Image (Inherited)',
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF93C5FD),
                            width: 1.5,
                          ),
                        ),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: generalPrimary.bytes != null
                                  ? Image.memory(
                                      generalPrimary.bytes!,
                                      fit: BoxFit.cover,
                                      width: 54,
                                      height: 54,
                                      errorBuilder:
                                          (context, error, stackTrace) =>
                                              const Icon(
                                                Icons.image_outlined,
                                                size: 18,
                                                color: Color(0xFF9CA3AF),
                                              ),
                                    )
                                  : SafeImage(
                                      source:
                                          generalPrimary.remoteUrl ??
                                          generalPrimary.storagePath,
                                      fit: BoxFit.cover,
                                      height: 54,
                                      fallback: const Icon(
                                        Icons.image_outlined,
                                        size: 18,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                    ),
                            ),
                            Positioned(
                              bottom: 2,
                              right: 2,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF2563EB),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.link_rounded,
                                  size: 8,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ] else ...[
                    for (int i = 0; i < currentTabImages.length; i++) ...[
                      InkWell(
                        onTap: () => setState(() => _selectedImageIndex = i),
                        borderRadius: BorderRadius.circular(6),
                        child: Stack(
                          children: [
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _selectedImageIndex == i
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFFE5E7EB),
                                  width: _selectedImageIndex == i ? 2 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: currentTabImages[i].bytes != null
                                    ? Image.memory(
                                        currentTabImages[i].bytes!,
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.image_outlined,
                                                  size: 18,
                                                  color: Color(0xFF9CA3AF),
                                                ),
                                      )
                                    : SafeImage(
                                        source:
                                            currentTabImages[i].remoteUrl ??
                                            currentTabImages[i].storagePath,
                                        fit: BoxFit.cover,
                                        fallback: const Icon(
                                          Icons.image_outlined,
                                          size: 18,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                              ),
                            ),
                            if (currentTabImages[i].isPrimary ||
                                currentTabImages[i].isColorPrimary)
                              Positioned(
                                top: 2,
                                right: 2,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: currentTabImages[i].isPrimary
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF7C3AED),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                  // Add image tile (Requirement 6)
                  Tooltip(
                    message: _selectedMediaTabOptionId == null
                        ? 'Upload general image'
                        : (isInheritingGeneral
                            ? 'Upload $currentTabColorName override image'
                            : 'Upload for $currentTabColorName'),
                    child: InkWell(
                      onTap: _pickImages,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isInheritingGeneral
                                ? const Color(0xFF93C5FD)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: isInheritingGeneral
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Bottom Action Buttons & Recommendations
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _pickImages,
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: Text(
                  _selectedMediaTabOptionId == null
                      ? 'Add Image'
                      : (isInheritingGeneral
                          ? 'Add $currentTabColorName Override Image'
                          : 'Add $currentTabColorName Image'),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF374151),
                  side: const BorderSide(color: Color(0xFFD1D5DB)),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (isInheritingGeneral)
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _selectedMediaTabOptionId = null;
                      _selectedImageIndex = 0;
                    });
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: const Text('Manage General Images'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF64748B),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (hasImages && currentImage != null) ...[
                OutlinedButton.icon(
                  onPressed: _replaceCurrentImage,
                  icon: const Icon(Icons.sync_rounded, size: 15),
                  label: const Text('Replace Image'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!currentImage.isPrimary)
                  Tooltip(
                    message: 'Use this image as the default product image.',
                    child: OutlinedButton.icon(
                      onPressed: _setCurrentImageProductPrimary,
                      icon: const Icon(Icons.star_outline_rounded, size: 15),
                      label: const Text('Set Product Primary'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                        side: const BorderSide(color: Color(0xFFFDE68A)),
                        backgroundColor: const Color(0xFFFFFBEB),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                if (currentImage.colorOptionValueId != null &&
                    !currentImage.isColorPrimary)
                  OutlinedButton.icon(
                    onPressed: _setCurrentImageColorPrimary,
                    icon: const Icon(Icons.color_lens_outlined, size: 15),
                    label: Text('Set as $currentTabColorName Primary'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF6D28D9),
                      side: const BorderSide(color: Color(0xFFDDD6FE)),
                      backgroundColor: const Color(0xFFF5F3FF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'PNG, JPG, WEBP up to 10MB  •  800 × 1000 recommended',
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }

  // Card 5: Inventory Settings
  Widget _buildInventorySettingsCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.settings_outlined,
            title: 'Inventory Settings',
            subtitle: 'Configure SKU, barcode and stock tracking.',
          ),
          const SizedBox(height: 18),

          _buildFieldLabel('System SKU Identifier', isRequired: true),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final isTight = constraints.maxWidth < 560;
              final autoGenBtn = OutlinedButton.icon(
                onPressed: _generateSku,
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('Auto-generate'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB45309),
                  side: const BorderSide(color: Color(0xFFFDE68A)),
                  backgroundColor: const Color(0xFFFFFBEB),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );

              final regenBtn = (_hasVariants && _stagedVariants.isNotEmpty)
                  ? Tooltip(
                      message:
                          'Reset all variant SKUs using the current System SKU Identifier',
                      child: OutlinedButton.icon(
                        onPressed: () => _handleBaseSkuCascade(forceAll: true),
                        icon: const Icon(Icons.refresh_rounded, size: 14),
                        label: const Text('Regenerate Variant SKUs'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4B5563),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          backgroundColor: const Color(0xFFF8FAFC),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          textStyle: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  : null;

              if (isTight && regenBtn != null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextInput(
                            controller: _skuController,
                            focusNode: _skuFocusNode,
                            hint: 'Auto-generated SKU',
                            onChanged: (_) {
                              if (_skuError != null) {
                                setState(() => _skuError = null);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        autoGenBtn,
                      ],
                    ),
                    const SizedBox(height: 8),
                    regenBtn,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(
                    child: _buildTextInput(
                      controller: _skuController,
                      focusNode: _skuFocusNode,
                      hint: 'Auto-generated SKU',
                      onChanged: (_) {
                        if (_skuError != null) setState(() => _skuError = null);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  autoGenBtn,
                  if (regenBtn != null) ...[
                    const SizedBox(width: 8),
                    regenBtn,
                  ],
                ],
              );
            },
          ),
          if (_skuError != null) ...[
            const SizedBox(height: 4),
            Text(
              _skuError!,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
          const SizedBox(height: 16),

          _buildFieldLabel('Barcode (UPC/EAN)'),
          const SizedBox(height: 6),
          _buildTextInput(
            controller: _barcodeController,
            hint: 'Scan or type barcode',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 24),

          // ── Inventory Tracking ──────────────────────────────────────────
          Text(
            'Inventory Tracking',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Choose how ThreadStock should manage inventory for this product.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Option 1 — Track Inventory
              Expanded(
                child: _InventoryTrackingCard(
                  selected: _trackStockLevels,
                  icon: Icons.inventory_2_outlined,
                  title: 'Track Inventory',
                  description:
                      'Track stock quantities, sales deductions and inventory movements.',
                  onTap: () => setState(() => _trackStockLevels = true),
                ),
              ),
              const SizedBox(width: 10),
              // Option 2 — Don't Track Inventory
              Expanded(
                child: _InventoryTrackingCard(
                  selected: !_trackStockLevels,
                  icon: Icons.all_inclusive_rounded,
                  title: "Don't Track Inventory",
                  description:
                      'Sell this product without maintaining stock quantities.',
                  onTap: () => setState(() => _trackStockLevels = false),
                ),
              ),
            ],
          ),

          // ── Simple Product: Opening Inventory ───────────────────────────
          // Only visible for non-variant products that have Track Inventory on.
          // Variant products use the Variant Inventory matrix instead.
          if (!_hasVariants && _trackStockLevels) ...[
            const SizedBox(height: 24),
            Text(
              'Opening Inventory',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Set the initial stock quantity at your store location.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 14),
            _buildOpeningStockLocationDropdown(),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFieldLabel('Opening Stock'),
                      const SizedBox(height: 2),
                      Text(
                        'Initial quantity available at this location.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildTextInput(
                        controller: _openingStockController,
                        hint: '0',
                        fieldKey: const ValueKey('opening_stock_field'),
                        keyboardType: TextInputType.number,
                        enabled:
                            _locations.isNotEmpty &&
                            _selectedLocationId != null,
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFieldLabel('Low-Stock Threshold'),
                      const SizedBox(height: 2),
                      Text(
                        'Alert when stock falls below this level.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildTextInput(
                        controller: _reorderPointController,
                        hint: 'e.g. 5',
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // Card: Product Variants & Options
  Widget _buildVariantsConfigurationCard() {
    // Combine available library options with any selected generator/staged options
    final allColors = <String>[..._availableColors];
    for (final c in _generatorColors) {
      if (!allColors.contains(c)) allColors.add(c);
    }
    final allSizes = <String>[..._availableSizes];
    for (final s in _generatorSizes) {
      if (!allSizes.contains(s)) allSizes.add(s);
    }
    final sortedAllSizes = _sortSizes(allSizes);

    final enabledVariants = _stagedVariants.where((v) => v.isEnabled).toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header & Switch
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: _buildCardHeader(
                  icon: Icons.style_outlined,
                  title: 'Product Variants & Options',
                  subtitle: 'Enable variations such as Color and Size.',
                ),
              ),
              const SizedBox(width: 12),
              Row(
                children: [
                  Text(
                    _hasVariants ? 'Product with Variants' : 'Simple Product',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _hasVariants
                          ? const Color(0xFFB45309)
                          : const Color(0xFF4B5563),
                    ),
                  ),
                  const SizedBox(width: 8),
                  widget.businessId != null
                      ? Switch(
                          key: const ValueKey('has_variants_switch'),
                          value: _hasVariants,
                          onChanged: (val) {
                            setState(() {
                              _hasVariants = val;
                            });
                          },
                          activeThumbColor: Colors.white,
                          activeTrackColor: const Color(0xFFB45309),
                          inactiveThumbColor: Colors.white,
                          inactiveTrackColor: const Color(0xFFD1D5DB),
                        )
                      : CupertinoSwitch(
                          key: const ValueKey('has_variants_switch'),
                          value: _hasVariants,
                          onChanged: (val) {
                            setState(() {
                              _hasVariants = val;
                            });
                          },
                          activeTrackColor: const Color(0xFFB45309),
                        ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (!_hasVariants) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pricing',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Set the unit cost and selling price for this product.',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Gross Margin: ',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: const Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              _calculatedGrossMargin,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF1E293B),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFieldLabel(
                              'Unit Cost (INR)',
                              isRequired: true,
                            ),
                            const SizedBox(height: 6),
                            _buildTextInput(
                              fieldKey: const ValueKey('default_cost_input'),
                              controller: _costPriceController,
                              prefixText: '₹ ',
                              hint: '0.00',
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFieldLabel(
                              'Selling Price (INR)',
                              isRequired: true,
                            ),
                            const SizedBox(height: 6),
                            _buildTextInput(
                              fieldKey: const ValueKey('default_retail_input'),
                              controller: _retailPriceController,
                              prefixText: '₹ ',
                              hint: '0.00',
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_pricingError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _pricingError!,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            // 2. Combination Generator Container (Colors / Sizes)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFDFBF7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF3E8D8)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Combination Generator',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                      Text(
                        'Select or enter options to generate combinations',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Colors Row
                  Text(
                    'Colors:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final color in allColors)
                        FilterChip(
                          label: Text(color),
                          selected: _generatorColors.contains(color),
                          backgroundColor: Colors.white,
                          selectedColor: const Color(0xFFFDE68A),
                          checkmarkColor: const Color(0xFFB45309),
                          side: BorderSide(
                            color: _generatorColors.contains(color)
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFFE5E7EB),
                          ),
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: _generatorColors.contains(color)
                                ? const Color(0xFFB45309)
                                : const Color(0xFF374151),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _generatorColors.add(color);
                              } else {
                                final colorId = _getColorOptionId(color);
                                final hasAssignedImages = _images.any(
                                  (img) => img.colorOptionValueId == colorId,
                                );
                                if (hasAssignedImages && mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '$color is no longer selected. Its assigned images will not be used.',
                                      ),
                                      backgroundColor: const Color(0xFFD97706),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  if (_selectedMediaTabOptionId == colorId) {
                                    _selectedMediaTabOptionId = null;
                                  }
                                }
                                _generatorColors.remove(color);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customColorController,
                          style: GoogleFonts.inter(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText:
                                'Add custom color (e.g. Charcoal or comma-separated)',
                            hintStyle: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF9CA3AF),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(
                                color: Color(0xFFD1D5DB),
                              ),
                            ),
                            isDense: true,
                          ),
                          onSubmitted: (val) {
                            if (val.trim().isNotEmpty) {
                              _addCustomColor(val);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          final val = _customColorController.text;
                          if (val.trim().isNotEmpty) {
                            _addCustomColor(val);
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text(
                          '+ Add Color',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Sizes Row
                  Text(
                    'Sizes:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final size in sortedAllSizes)
                        FilterChip(
                          label: Text(size),
                          selected: _generatorSizes.contains(size),
                          backgroundColor: Colors.white,
                          selectedColor: const Color(0xFFFDE68A),
                          checkmarkColor: const Color(0xFFB45309),
                          side: BorderSide(
                            color: _generatorSizes.contains(size)
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFFE5E7EB),
                          ),
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: _generatorSizes.contains(size)
                                ? const Color(0xFFB45309)
                                : const Color(0xFF374151),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _generatorSizes.add(size);
                              } else {
                                _generatorSizes.remove(size);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customSizeController,
                          style: GoogleFonts.inter(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Add custom size (e.g. 42 or 32W/34L)',
                            hintStyle: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF9CA3AF),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(
                                color: Color(0xFFD1D5DB),
                              ),
                            ),
                            isDense: true,
                          ),
                          onSubmitted: (val) {
                            if (val.trim().isNotEmpty) {
                              _addCustomSize(val);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          final val = _customSizeController.text;
                          if (val.trim().isNotEmpty) {
                            _addCustomSize(val);
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text(
                          '+ Add Size',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Add Variant Button
                  Row(
                    children: [
                      ElevatedButton.icon(
                        key: const ValueKey('add_variant_button'),
                        onPressed: _generateVariantCombinations,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                        label: const Text('Add Variant'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFB45309),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      ),
                      const Spacer(),
                      if (_stagedVariants.isNotEmpty)
                        TextButton(
                          onPressed: () =>
                              setState(() => _stagedVariants.clear()),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                          ),
                          child: const Text(
                            'Clear All',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 3. Default Pricing Section (Applied to all variants unless overridden)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Default Pricing',
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Applied to all variants unless overridden.',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (_stagedVariants.isNotEmpty)
                        TextButton.icon(
                          key: const ValueKey('apply_defaults_button'),
                          onPressed: _applyDefaultsToAllVariants,
                          icon: const Icon(Icons.sync_rounded, size: 14),
                          label: const Text('Apply Defaults to All Variants'),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFB45309),
                            backgroundColor: const Color(0xFFFFFBEB),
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
                              side: const BorderSide(color: Color(0xFFFDE68A)),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFieldLabel(
                              'Default Unit Cost (INR)',
                              isRequired: true,
                            ),
                            const SizedBox(height: 6),
                            _buildTextInput(
                              fieldKey: const ValueKey('default_cost_input'),
                              controller: _costPriceController,
                              prefixText: '₹ ',
                              hint: '0.00',
                              onChanged: (_) {
                                _updateStagedVariantsPricingFromDefaults();
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFieldLabel(
                              'Default Selling Price (INR)',
                              isRequired: true,
                            ),
                            const SizedBox(height: 6),
                            _buildTextInput(
                              fieldKey: const ValueKey('default_retail_input'),
                              controller: _retailPriceController,
                              prefixText: '₹ ',
                              hint: '0.00',
                              onChanged: (_) {
                                _updateStagedVariantsPricingFromDefaults();
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 4. Variant Inventory Section (Location & Matrix)
            // Hidden when Don't Track Inventory is selected.
            if (_trackStockLevels) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Variant Inventory',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select opening stock location and enter initial quantities per variant. Disabled combinations are excluded from creation.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Location Dropdown above matrix
                    _buildOpeningStockLocationDropdown(),
                    const SizedBox(height: 14),

                    // Rule summary banner
                    if (_stagedVariants.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7).withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.inventory_2_outlined,
                              size: 16,
                              color: Color(0xFFB45309),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${enabledVariants.length} variants will be created • $_totalOpeningUnits opening units',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF92400E),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Color x Size Matrix
                    if (_matrixColors.isNotEmpty &&
                        _matrixSizes.isNotEmpty &&
                        _stagedVariants.isNotEmpty) ...[
                      _VariantInventoryMatrix(
                        colors: _matrixColors,
                        sizes: _matrixSizes,
                        stagedVariants: _stagedVariants,
                        getColorDot: _getColorDot,
                        findVariant: _findMatrixVariant,
                        onVariantChanged: () => setState(() {}),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ] else ...[
              // Don't Track Inventory: show informational note instead of matrix
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Inventory is not tracked for this product. Variants can still be created for colour, size and pricing — but ThreadStock will not maintain stock quantities.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF4B5563),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],

            // 5. Variant Details Table
            _buildVariantDetailsTable(),
          ],
        ],
      ),
    );
  }

  Color _getColorDot(String colorName) {
    final lower = colorName.toLowerCase();
    if (lower.contains('black')) return const Color(0xFF0F172A);
    if (lower.contains('white')) return const Color(0xFFE2E8F0);
    if (lower.contains('navy') || lower.contains('blue'))
      return const Color(0xFF1E3A8A);
    if (lower.contains('grey') || lower.contains('gray'))
      return const Color(0xFF64748B);
    if (lower.contains('beige') || lower.contains('cream'))
      return const Color(0xFFD4B996);
    if (lower.contains('red')) return const Color(0xFFDC2626);
    return const Color(0xFF94A3B8);
  }

  List<String> get _matrixColors {
    final colors = <String>[];
    for (final c in _generatorColors) {
      if (!colors.contains(c)) colors.add(c);
    }
    for (final v in _stagedVariants) {
      if (v.color != null && !colors.contains(v.color)) {
        colors.add(v.color!);
      }
    }
    return colors;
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

  List<String> get _matrixSizes {
    final sizes = <String>[];
    for (final s in _generatorSizes) {
      if (!sizes.contains(s)) sizes.add(s);
    }
    for (final v in _stagedVariants) {
      if (v.size != null && !sizes.contains(v.size)) {
        sizes.add(v.size!);
      }
    }
    return _sortSizes(sizes);
  }

  StagedVariantItem? _findMatrixVariant(String color, String size) {
    return _stagedVariants
        .where(
          (v) =>
              (v.color?.toLowerCase() == color.toLowerCase()) &&
              (v.size?.toLowerCase() == size.toLowerCase()),
        )
        .firstOrNull;
  }

  Widget _buildOpeningStockLocationDropdown() {
    final hasNoLocations = _locations.isEmpty && !_isLoadingLocations;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: _buildFieldLabel(
                'Opening Stock Location',
                isRequired: true,
              ),
            ),
            if (!hasNoLocations)
              InkWell(
                onTap: _showAddLocationModal,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 2,
                    horizontal: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '+ Add location',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),

        // Zero-locations warning banner
        if (hasNoLocations) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_off_outlined,
                  size: 18,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No location configured',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Create a location before adding stock.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _showAddLocationModal,
                        icon: const Icon(Icons.add_rounded, size: 14),
                        label: const Text('Create Location'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB45309),
                          side: const BorderSide(color: Color(0xFFFDE68A)),
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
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
              ],
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _locationError != null
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFD1D5DB),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                value:
                    (_selectedLocationId != null &&
                        _locations.any((l) => l.id == _selectedLocationId))
                    ? _selectedLocationId
                    : null,
                isExpanded: true,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF6B7280),
                ),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF1F2937),
                  fontWeight: FontWeight.w500,
                ),
                hint: Text(
                  _isLoadingLocations
                      ? 'Loading locations...'
                      : 'Select opening stock location',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF9CA3AF),
                  ),
                ),
                items: [
                  ..._locations.map((loc) {
                    return DropdownMenuItem<String?>(
                      value: loc.id,
                      child: Text(loc.name),
                    );
                  }),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  final matched = _locations
                      .where((l) => l.id == val)
                      .firstOrNull;
                  if (matched != null) {
                    setState(() {
                      _selectedLocationId = matched.id;
                      _selectedLocationName = matched.name;
                      _locationError = null;
                    });
                  }
                },
              ),
            ),
          ),
        ],

        if (_locationError != null) ...[
          const SizedBox(height: 4),
          Text(
            _locationError!,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFFDC2626),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildVariantDetailsTable() {
    final enabledVariants = _stagedVariants.where((v) => v.isEnabled).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Variant Details',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Configured Variants (${enabledVariants.length})',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pricing and SKU inherit from defaults. Override cost, price, or stock per variant below.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: _addSingleStagedVariant,
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('+ Add Single Variant'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB45309),
                side: const BorderSide(color: Color(0xFFFDE68A)),
                backgroundColor: const Color(0xFFFFFBEB),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (enabledVariants.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Text(
              'No active variants configured. Generate variants or add a single variant above.',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
              ),
            ),
          )
        else ...[
          if (_duplicateSkusInProduct.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Duplicate SKU detected: ${_duplicateSkusInProduct.join(", ")}. Each variant must have a unique SKU.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  color: const Color(0xFFF8FAFC),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text('Variant', style: _vColStyle),
                      ),
                      Expanded(flex: 4, child: Text('SKU', style: _vColStyle)),
                      Expanded(flex: 2, child: Text('Cost', style: _vColStyle)),
                      Expanded(
                        flex: 2,
                        child: Text('Price', style: _vColStyle),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('Margin', style: _vColStyle),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('Stock', style: _vColStyle),
                      ),
                      const SizedBox(width: 36),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                // Variant Rows
                for (int i = 0; i < enabledVariants.length; i++) ...[
                  _buildStagedVariantRow(enabledVariants[i]),
                  if (i < enabledVariants.length - 1)
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryCard() {
    final enabledCount = _hasVariants
        ? _stagedVariants.where((v) => v.isEnabled).length
        : 1;
    final totalUnits = _totalOpeningUnits;
    final locName = _selectedLocationName ?? 'Not selected';
    final costText = _formatPriceDisplay(_defaultCostCents);
    final priceText = _formatPriceDisplay(_defaultRetailCents);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFDFBF7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF3E8D8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDE68A).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  size: 16,
                  color: Color(0xFFB45309),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Live Summary',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF92400E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _buildSummaryChip(
                icon: Icons.layers_outlined,
                label: '$enabledCount active variants',
              ),
              _buildSummaryChip(
                icon: Icons.inventory_2_outlined,
                label: '$totalUnits opening units',
              ),
              _buildSummaryChip(
                icon: Icons.location_on_outlined,
                label: 'Location: $locName',
              ),
              _buildSummaryChip(
                icon: Icons.payments_outlined,
                label: 'Default cost: $costText',
              ),
              _buildSummaryChip(
                icon: Icons.sell_outlined,
                label: 'Default price: $priceText',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryChip({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF6B7280)),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle get _vColStyle => GoogleFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: const Color(0xFF64748B),
  );

  void _generateVariantCombinations() {
    final customC = _customColorController.text.trim();
    if (customC.isNotEmpty) {
      _addCustomColor(customC);
    }

    final customS = _customSizeController.text.trim();
    if (customS.isNotEmpty) {
      _addCustomSize(customS);
    }

    if (_generatorColors.isEmpty && _generatorSizes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select or enter at least one color or size.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final colorsToUse = _generatorColors.isNotEmpty
        ? _generatorColors
        : <String?>[null];
    final sizesToUse = _generatorSizes.isNotEmpty
        ? _generatorSizes
        : <String?>[null];

    final defaultCostCents = _defaultCostCents;
    final defaultRetailCents = _defaultRetailCents;

    int added = 0;
    for (final c in colorsToUse) {
      for (final s in sizesToUse) {
        final existing = _stagedVariants
            .where(
              (v) =>
                  (v.color?.toLowerCase() == c?.toLowerCase()) &&
                  (v.size?.toLowerCase() == s?.toLowerCase()),
            )
            .firstOrNull;

        if (existing != null) {
          existing.isEnabled = true;
          continue;
        }

        // Use the centralized SkuGeneratorService for canonical variant SKU generation.
        final rawBase = _skuController.text.trim();
        final effectiveBase = rawBase.isNotEmpty
            ? SkuGeneratorService.normalizeBaseSku(rawBase)
            : SkuGeneratorService.generateBaseSku(
                brandName: _selectedBrand,
                productName: _nameController.text.trim(),
              );

        if (_skuController.text.trim().isEmpty) {
          _skuController.text = effectiveBase;
          _lastCascadedBaseSku = effectiveBase;
        }

        final sku = SkuGeneratorService.generateVariantSku(
          baseSku: effectiveBase,
          color: c,
          size: s,
        );

        _stagedVariants.add(
          StagedVariantItem(
            id: 'staged_${DateTime.now().millisecondsSinceEpoch}_$added',
            sku: sku,
            color: c,
            size: s,
            costPriceCents: defaultCostCents,
            retailPriceCents: defaultRetailCents,
            openingStock: 0,
            status: 'active',
            isEnabled: true,
            isSkuManuallyOverridden: false,
          ),
        );
        added++;
      }
    }

    setState(() {});
    if (added > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Generated $added variant combinations.'),
          backgroundColor: const Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _addSingleStagedVariant() {
    final rawBase = _skuController.text.trim();
    final effectiveBase = rawBase.isNotEmpty
        ? SkuGeneratorService.normalizeBaseSku(rawBase)
        : SkuGeneratorService.generateBaseSku(
            brandName: _selectedBrand,
            productName: _nameController.text.trim(),
          );
    if (_skuController.text.trim().isEmpty) {
      _skuController.text = effectiveBase;
      _lastCascadedBaseSku = effectiveBase;
    }
    final sku = SkuGeneratorService.generateVariantSku(
      baseSku: effectiveBase,
      size: 'One Size',
    );
    setState(() {
      _stagedVariants.add(
        StagedVariantItem(
          id: 'staged_${DateTime.now().millisecondsSinceEpoch}',
          sku: sku,
          color: null,
          size: 'One Size',
          costPriceCents: _defaultCostCents,
          retailPriceCents: _defaultRetailCents,
          openingStock: 0,
          status: 'active',
          isEnabled: true,
          isSkuManuallyOverridden: false,
        ),
      );
    });
  }

  Widget _buildStagedVariantRow(StagedVariantItem item) {
    final colorDisplay = item.color ?? '—';
    final sizeDisplay = item.size ?? '—';
    final label = item.color != null && item.size != null
        ? '$colorDisplay / $sizeDisplay'
        : (item.color ?? item.size ?? 'Variant');
    final isDuplicate = _duplicateSkusInProduct.contains(
      item.sku.trim().toUpperCase(),
    );

    return ThreadStockHoverRow(
      key: ValueKey('staged_variant_${item.id}'),
      rowId: item.id,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          // Options (Color / Size) + override badge
          Expanded(
            flex: 3,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ),
                if (item.isCostOverridden || item.isRetailOverridden)
                  Tooltip(
                    message: 'Reset to Default',
                    child: InkWell(
                      key: ValueKey(
                        'reset_defaults_${item.color}_${item.size}',
                      ),
                      onTap: () {
                        setState(() {
                          if (item.isCostOverridden) {
                            item.costPriceCents = _defaultCostCents;
                            item.costController.text = (_defaultCostCents / 100)
                                .toStringAsFixed(2);
                            item.isCostOverridden = false;
                          }
                          if (item.isRetailOverridden) {
                            item.retailPriceCents = _defaultRetailCents;
                            item.retailController.text =
                                (_defaultRetailCents / 100).toStringAsFixed(2);
                            item.isRetailOverridden = false;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.edit_outlined,
                              size: 9,
                              color: Color(0xFFB45309),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Custom',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFB45309),
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Inherited',
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF15803D),
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // SKU
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Tooltip(
                message: isDuplicate ? 'Duplicate SKU: ${item.sku}' : '',
                child: TextField(
                  controller: item.skuController,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDuplicate ? const Color(0xFFDC2626) : null,
                  ),
                  decoration: _tableInputDeco(hasError: isDuplicate),
                  onChanged: (val) {
                    item.sku = val.trim();
                    item.isSkuManuallyOverridden = true;
                    setState(() {});
                  },
                ),
              ),
            ),
          ),
          // Cost
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                controller: item.costController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: GoogleFonts.inter(fontSize: 12),
                decoration: _tableInputDeco(prefix: '₹'),
                onChanged: (val) {
                  final parsed = double.tryParse(val.trim()) ?? 0.0;
                  item.costPriceCents = (parsed * 100).round();
                  item.isCostOverridden = true;
                  setState(() {});
                },
              ),
            ),
          ),
          // Retail
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                controller: item.retailController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _tableInputDeco(prefix: '₹'),
                onChanged: (val) {
                  final parsed = double.tryParse(val.trim()) ?? 0.0;
                  item.retailPriceCents = (parsed * 100).round();
                  item.isRetailOverridden = true;
                  setState(() {});
                },
              ),
            ),
          ),
          // Margin %
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                item.marginPercentage == item.marginPercentage.roundToDouble()
                    ? '${item.marginPercentage.toInt()}%'
                    : '${item.marginPercentage.toStringAsFixed(1)}%',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: item.marginPercentage >= 0
                      ? const Color(0xFF047857)
                      : const Color(0xFFDC2626),
                ),
              ),
            ),
          ),
          // Opening Stock
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                key: ValueKey('table_stock_${item.color}_${item.size}'),
                controller: item.stockController,
                keyboardType: TextInputType.number,
                style: GoogleFonts.inter(fontSize: 12),
                decoration: _tableInputDeco(),
                onChanged: (val) {
                  final qty = int.tryParse(val.trim()) ?? 0;
                  item.openingStock = qty < 0 ? 0 : qty;
                  setState(() {});
                },
              ),
            ),
          ),
          // Delete
          SizedBox(
            width: 36,
            child: IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 16,
                color: Color(0xFF94A3B8),
              ),
              hoverColor: const Color(0xFFFEE2E2),
              color: const Color(0xFFDC2626),
              tooltip: 'Remove or disable combination',
              onPressed: () {
                setState(() {
                  item.isEnabled = false;
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _tableInputDeco({String? prefix, bool hasError = false}) {
    return InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      prefixText: prefix,
      prefixStyle: GoogleFonts.inter(
        fontSize: 11,
        color: const Color(0xFF64748B),
      ),
      filled: true,
      fillColor: hasError ? const Color(0xFFFEF2F2) : Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1),
          width: hasError ? 1.5 : 1.0,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1),
          width: hasError ? 1.5 : 1.0,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: hasError ? const Color(0xFFDC2626) : const Color(0xFFB45309),
          width: 1.5,
        ),
      ),
    );
  }

  // Common UI Helpers
  Widget _buildCardHeader({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: const Color(0xFFFBF4EB),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: const Color(0xFFB45309)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              Text(
                subtitle,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFieldLabel(String label, {bool isRequired = false}) {
    return Text(
      isRequired ? '$label *' : label,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF374151),
      ),
    );
  }

  Widget _buildTextInput({
    required TextEditingController controller,
    FocusNode? focusNode,
    String? hint,
    String? prefixText,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
    bool enabled = true,
    Key? fieldKey,
    bool hasError = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasError
              ? const Color(0xFFDC2626)
              : (enabled ? const Color(0xFFD1D5DB) : const Color(0xFFE2E8F0)),
          width: hasError ? 1.5 : 1.0,
        ),
      ),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        keyboardType: keyboardType,
        style: GoogleFonts.inter(
          fontSize: 13,
          color: const Color(0xFF111827),
          fontWeight: FontWeight.w500,
        ),
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          prefixText: prefixText,
          prefixStyle: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF6B7280),
            fontWeight: FontWeight.w500,
          ),
          hintStyle: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF9CA3AF),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: InputBorder.none,
          isDense: true,
        ),
      ),
    );
  }

  Widget _buildNullableDropdown({
    required String? value,
    required String hint,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: (value != null && items.contains(value)) ? value : null,
          hint: Text(
            hint,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: Color(0xFF6B7280),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: items.map((it) {
            return DropdownMenuItem<String>(value: it, child: Text(it));
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildBrandDropdown() {
    final hasBrands = _brands.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _brandError != null
              ? const Color(0xFFDC2626)
              : const Color(0xFFD1D5DB),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: _brands.any((b) => b.id == _selectedBrandId)
              ? _selectedBrandId
              : null,
          hint: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _isLoadingBrands ? 'Loading brands...' : 'Select brand',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF9CA3AF),
              ),
            ),
          ),
          isExpanded: true,
          icon: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: [
            if (!hasBrands && !_isLoadingBrands) ...[
              DropdownMenuItem<String?>(
                value: null,
                enabled: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'No brands yet',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF9CA3AF),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ),
            ],
            ..._brands.map((b) {
              return DropdownMenuItem<String?>(
                value: b.id,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(b.name),
                ),
              );
            }),
            DropdownMenuItem<String?>(
              value: '__add_new_brand__',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Add new brand',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          onChanged: (val) {
            if (val == '__add_new_brand__') {
              _showAddBrandModal();
              return;
            }
            if (val == null) return;
            final matched = _brands.firstWhere((b) => b.id == val);
            setState(() {
              _selectedBrandId = matched.id;
              _selectedBrand = matched.name;
              _brandError = null;
            });
          },
        ),
      ),
    );
  }

  void _showAddBrandModal() {
    final brandController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.branding_watermark_outlined,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Add New Brand',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Create a brand for your business catalog.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 18),
                    RichText(
                      text: TextSpan(
                        text: 'Brand Name',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                        children: const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: brandController,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF111827),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter brand name',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFB45309),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        if (modalError != null) {
                          setModalState(() => modalError = null);
                        }
                      },
                      onSubmitted: (_) async {
                        if (isSaving) return;
                        final name = brandController.text.trim();
                        if (name.isEmpty) {
                          setModalState(
                            () => modalError = 'Enter a brand name.',
                          );
                          return;
                        }
                        setModalState(() => isSaving = true);
                        try {
                          final newBrand = await _brandProvider.createBrand(
                            name: name,
                            businessId: widget.businessId,
                          );
                          if (!mounted) return;
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          setState(() {
                            _selectedBrandId = newBrand.id;
                            _selectedBrand = newBrand.name;
                            _brandError = null;
                          });
                        } catch (e) {
                          setModalState(() {
                            isSaving = false;
                            if (e is StateError) {
                              modalError = e.message;
                            } else if (e is ArgumentError) {
                              modalError =
                                  e.message?.toString() ?? e.toString();
                            } else {
                              modalError =
                                  "We couldn't save this brand. Please try again.";
                            }
                          });
                        }
                      },
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = brandController.text.trim();
                          if (name.isEmpty) {
                            setModalState(
                              () => modalError = 'Enter a brand name.',
                            );
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            final newBrand = await _brandProvider.createBrand(
                              name: name,
                              businessId: widget.businessId,
                            );
                            if (!mounted) return;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            setState(() {
                              _selectedBrandId = newBrand.id;
                              _selectedBrand = newBrand.name;
                              _brandError = null;
                            });
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              if (e is StateError) {
                                modalError = e.message;
                              } else if (e is ArgumentError) {
                                modalError =
                                    e.message?.toString() ?? e.toString();
                              } else {
                                modalError =
                                    "We couldn't save this brand. Please try again.";
                              }
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                      : const Text('Save Brand'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCategoryDropdown() {
    final hasCategories = _categories.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _categoryError != null
              ? const Color(0xFFDC2626)
              : const Color(0xFFD1D5DB),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: _selectedCategoryId,
          hint: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _isLoadingCategories
                  ? 'Loading categories...'
                  : 'Select category',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF9CA3AF),
              ),
            ),
          ),
          isExpanded: true,
          icon: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: [
            if (!hasCategories && !_isLoadingCategories) ...[
              DropdownMenuItem<String?>(
                value: null,
                enabled: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'No categories yet',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF9CA3AF),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ),
            ],
            ..._categories.map((c) {
              return DropdownMenuItem<String?>(
                value: c.id,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(c.name),
                ),
              );
            }),
            DropdownMenuItem<String?>(
              value: '__add_new_category__',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Add new category',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          onChanged: (val) {
            if (val == '__add_new_category__') {
              _showAddCategoryModal();
              return;
            }
            if (val == null) return;
            final matched = _categories.firstWhere((c) => c.id == val);
            setState(() {
              _selectedCategoryId = matched.id;
              _selectedCategory = matched.name;
              _categoryError = null;
            });
          },
        ),
      ),
    );
  }

  void _showAddCategoryModal() {
    final categoryController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.category_outlined,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Add New Category',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Create a category for your product catalog.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 18),
                    RichText(
                      text: TextSpan(
                        text: 'CATEGORY NAME',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                        children: const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: categoryController,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF111827),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter category name',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFB45309),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        if (modalError != null) {
                          setModalState(() => modalError = null);
                        }
                      },
                      onSubmitted: (_) async {
                        if (isSaving) return;
                        final name = categoryController.text.trim();
                        if (name.isEmpty) {
                          setModalState(
                            () => modalError = 'Enter a category name.',
                          );
                          return;
                        }
                        setModalState(() => isSaving = true);
                        try {
                          final newCategory = await _categoryProvider
                              .createCategory(
                                name: name,
                                businessId: widget.businessId,
                              );
                          if (!mounted) return;
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          await _loadCategories();
                          setState(() {
                            _selectedCategoryId = newCategory.id;
                            _selectedCategory = newCategory.name;
                            _categoryError = null;
                          });
                        } catch (e) {
                          setModalState(() {
                            isSaving = false;
                            if (e is StateError) {
                              modalError = e.message;
                            } else if (e is ArgumentError) {
                              modalError =
                                  e.message?.toString() ?? e.toString();
                            } else {
                              modalError = e
                                  .toString()
                                  .replaceAll('Exception: ', '')
                                  .replaceAll('Bad state: ', '');
                            }
                          });
                        }
                      },
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = categoryController.text.trim();
                          if (name.isEmpty) {
                            setModalState(
                              () => modalError = 'Enter a category name.',
                            );
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            final newCategory = await _categoryProvider
                                .createCategory(
                                  name: name,
                                  businessId: widget.businessId,
                                );
                            if (!mounted) return;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            await _loadCategories();
                            setState(() {
                              _selectedCategoryId = newCategory.id;
                              _selectedCategory = newCategory.name;
                              _categoryError = null;
                            });
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              if (e is StateError) {
                                modalError = e.message;
                              } else if (e is ArgumentError) {
                                modalError =
                                    e.message?.toString() ?? e.toString();
                              } else {
                                modalError = e
                                    .toString()
                                    .replaceAll('Exception: ', '')
                                    .replaceAll('Bad state: ', '');
                              }
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                      : const Text('Add Category'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCollectionDropdown() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: _selectedCollectionId,
          hint: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _isLoadingCollections
                  ? 'Loading collections...'
                  : 'Select collection',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF9CA3AF),
              ),
            ),
          ),
          isExpanded: true,
          icon: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'No collection (Optional)',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ),
            ),
            ..._collections.map((c) {
              final label = (c.season != null && c.season!.trim().isNotEmpty)
                  ? '${c.name} (${c.season})'
                  : c.name;
              return DropdownMenuItem<String?>(
                value: c.id,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(label),
                ),
              );
            }),
            DropdownMenuItem<String?>(
              value: '__add_new_collection__',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Add new collection',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          onChanged: (val) {
            if (val == '__add_new_collection__') {
              _showAddCollectionModal();
              return;
            }
            if (val == null) {
              setState(() {
                _selectedCollectionId = null;
                _selectedCollection = null;
              });
              return;
            }
            final matched = _collections.firstWhere((c) => c.id == val);
            setState(() {
              _selectedCollectionId = matched.id;
              _selectedCollection = matched.name;
            });
          },
        ),
      ),
    );
  }

  void _showAddCollectionModal() {
    final nameController = TextEditingController();
    final seasonController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: Text(
                'Create Collection',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        text: 'Collection Name ',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF374151),
                        ),
                        children: const [
                          TextSpan(
                            text: '*',
                            style: TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF181513),
                      ),
                      decoration: InputDecoration(
                        hintText: 'e.g. Summer 2026',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFB45309),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        if (modalError != null) {
                          setModalState(() => modalError = null);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Season',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: seasonController,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF181513),
                      ),
                      decoration: InputDecoration(
                        hintText: 'e.g. Summer, Festive, Spring',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFD1D5DB),
                          ),
                        ),
                      ),
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = nameController.text.trim();
                          if (name.isEmpty) {
                            setModalState(
                              () => modalError = 'Enter a collection name.',
                            );
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            final newCollection = await _collectionProvider
                                .createCollection(
                                  name: name,
                                  season: seasonController.text.trim().isEmpty
                                      ? null
                                      : seasonController.text.trim(),
                                  businessId: widget.businessId,
                                );
                            if (!mounted) return;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            setState(() {
                              _selectedCollectionId = newCollection.id;
                              _selectedCollection = newCollection.name;
                            });
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              if (e is StateError) {
                                modalError = e.message;
                              } else if (e is ArgumentError) {
                                modalError =
                                    e.message?.toString() ?? e.toString();
                              } else {
                                modalError = e
                                    .toString()
                                    .replaceAll('Exception: ', '')
                                    .replaceAll('StateError: ', '');
                              }
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                      : const Text('Create Collection'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSupplierDropdown() {
    final hasSuppliers = _suppliers.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _supplierError != null
              ? const Color(0xFFDC2626)
              : const Color(0xFFD1D5DB),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: _selectedSupplierId,
          hint: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _isLoadingSuppliers ? 'Loading suppliers...' : 'Select supplier',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF9CA3AF),
              ),
            ),
          ),
          isExpanded: true,
          icon: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: [
            if (!hasSuppliers && !_isLoadingSuppliers) ...[
              DropdownMenuItem<String?>(
                value: '__no_suppliers__',
                enabled: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'No suppliers yet',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF9CA3AF),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ),
            ],
            ..._suppliers.map((s) {
              return DropdownMenuItem<String?>(
                value: s.id,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(s.name),
                ),
              );
            }),
            DropdownMenuItem<String?>(
              value: '__add_new_supplier__',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '+ Add new supplier',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          onChanged: (val) {
            if (val == '__add_new_supplier__') {
              _showAddSupplierModal();
              return;
            }
            if (val == null || val == '__no_suppliers__') return;
            final matched = _suppliers.where((s) => s.id == val).firstOrNull;
            if (matched != null) {
              setState(() {
                _selectedSupplierId = matched.id;
                _selectedSupplier = matched.name;
                _supplierError = null;
              });
            }
          },
        ),
      ),
    );
  }

  void _showAddSupplierModal() {
    final supplierController = TextEditingController();
    final emailController = TextEditingController();
    final phoneController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.business_outlined,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Add New Supplier',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add a supplier or mill partner to your business catalog.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 18),
                    RichText(
                      text: TextSpan(
                        text: 'Supplier Name',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                        children: const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: supplierController,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Enter supplier name',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFD1D5DB),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFB45309),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onSubmitted: (_) async {
                        if (isSaving) return;
                        final name = supplierController.text.trim();
                        if (name.isEmpty) {
                          setModalState(
                            () => modalError = 'Enter a supplier name.',
                          );
                          return;
                        }
                        setModalState(() {
                          isSaving = true;
                          modalError = null;
                        });
                        try {
                          final newSupplier = await _supplierRepository
                              .createSupplier(
                                name: name,
                                contactEmail:
                                    emailController.text.trim().isNotEmpty
                                    ? emailController.text.trim()
                                    : null,
                                contactPhone:
                                    phoneController.text.trim().isNotEmpty
                                    ? phoneController.text.trim()
                                    : null,
                                businessId: widget.businessId,
                              );
                          if (!mounted) return;
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          await _loadSuppliers();
                          setState(() {
                            _selectedSupplierId = newSupplier.id;
                            _selectedSupplier = newSupplier.name;
                            _supplierError = null;
                          });
                        } catch (e) {
                          setModalState(() {
                            isSaving = false;
                            if (e is StateError) {
                              modalError = e.message;
                            } else if (e is ArgumentError) {
                              modalError =
                                  e.message?.toString() ?? e.toString();
                            } else {
                              modalError = e
                                  .toString()
                                  .replaceAll('Exception: ', '')
                                  .replaceAll('Bad state: ', '');
                            }
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Contact Email (Optional)',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        hintText: 'e.g. orders@supplier.com',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFD1D5DB),
                          ),
                        ),
                      ),
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = supplierController.text.trim();
                          if (name.isEmpty) {
                            setModalState(
                              () => modalError = 'Enter a supplier name.',
                            );
                            return;
                          }
                          setModalState(() {
                            isSaving = true;
                            modalError = null;
                          });
                          try {
                            final newSupplier = await _supplierRepository
                                .createSupplier(
                                  name: name,
                                  contactEmail:
                                      emailController.text.trim().isNotEmpty
                                      ? emailController.text.trim()
                                      : null,
                                  contactPhone:
                                      phoneController.text.trim().isNotEmpty
                                      ? phoneController.text.trim()
                                      : null,
                                  businessId: widget.businessId,
                                );
                            if (!mounted) return;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            await _loadSuppliers();
                            setState(() {
                              _selectedSupplierId = newSupplier.id;
                              _selectedSupplier = newSupplier.name;
                              _supplierError = null;
                            });
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              if (e is StateError) {
                                modalError = e.message;
                              } else if (e is ArgumentError) {
                                modalError =
                                    e.message?.toString() ?? e.toString();
                              } else {
                                modalError = e
                                    .toString()
                                    .replaceAll('Exception: ', '')
                                    .replaceAll('Bad state: ', '');
                              }
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                      : const Text('Add Supplier'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddLocationModal() {
    final locationController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Add Stock Location',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add a storage facility, warehouse, or retail location.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 18),
                    RichText(
                      text: TextSpan(
                        text: 'LOCATION NAME',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                        children: const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: locationController,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF111827),
                      ),
                      decoration: InputDecoration(
                        hintText: 'e.g. Main Facility, Backroom A',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: modalError != null
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFB45309),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        if (modalError != null) {
                          setModalState(() => modalError = null);
                        }
                      },
                      onSubmitted: (_) async {
                        if (isSaving) return;
                        final name = locationController.text.trim();
                        if (name.isEmpty) {
                          setModalState(
                            () => modalError = 'Enter a location name.',
                          );
                          return;
                        }
                        setModalState(() => isSaving = true);
                        try {
                          final newLocation = await _locationRepository
                              .createLocation(
                                name: name,
                                businessId: widget.businessId,
                              );
                          if (!mounted) return;
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          await _loadLocations();
                          setState(() {
                            _selectedLocationId = newLocation.id;
                            _selectedLocationName = newLocation.name;
                            _locationError = null;
                          });
                          if (CurrentBusinessService
                                  .instance
                                  .currentLocationId ==
                              null) {
                            CurrentBusinessService.instance
                                .setCurrentLocationId(newLocation.id);
                          }
                        } catch (e) {
                          setModalState(() {
                            isSaving = false;
                            if (e is StateError) {
                              modalError = e.message;
                            } else if (e is ArgumentError) {
                              modalError =
                                  e.message?.toString() ?? e.toString();
                            } else {
                              modalError = e
                                  .toString()
                                  .replaceAll('Exception: ', '')
                                  .replaceAll('Bad state: ', '');
                            }
                          });
                        }
                      },
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = locationController.text.trim();
                          if (name.isEmpty) {
                            setModalState(
                              () => modalError = 'Enter a location name.',
                            );
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            final newLocation = await _locationRepository
                                .createLocation(
                                  name: name,
                                  businessId: widget.businessId,
                                );
                            if (!mounted) return;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            await _loadLocations();
                            setState(() {
                              _selectedLocationId = newLocation.id;
                              _selectedLocationName = newLocation.name;
                              _locationError = null;
                            });
                          } catch (e) {
                            setModalState(() {
                              isSaving = false;
                              if (e is StateError) {
                                modalError = e.message;
                              } else if (e is ArgumentError) {
                                modalError =
                                    e.message?.toString() ?? e.toString();
                              } else {
                                modalError = e
                                    .toString()
                                    .replaceAll('Exception: ', '')
                                    .replaceAll('Bad state: ', '');
                              }
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                      : const Text('Add Location'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _addTag(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    if (_tags.any((t) => t.toLowerCase() == lower)) return;
    if (_tags.length >= 15) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum 15 tags per product.'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      _tags.add(trimmed);
    });
  }

  void _removeTag(String tag) {
    setState(() {
      _tags.remove(tag);
    });
  }

  void _showAddTagDialog() {
    final tagCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Add Workspace Tag',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: tagCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Summer Capsule',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) {
            _addTag(value);
            Navigator.pop(ctx);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              _addTag(tagCtrl.text);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
            ),
            child: const Text('Add Tag'),
          ),
        ],
      ),
    );
  }
}

class _SuggestedTagChip extends StatefulWidget {
  final String tag;
  final VoidCallback onTap;

  const _SuggestedTagChip({required this.tag, required this.onTap});

  @override
  State<_SuggestedTagChip> createState() => _SuggestedTagChipState();
}

class _SuggestedTagChipState extends State<_SuggestedTagChip> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _isHovered ? const Color(0xFFFFFBEB) : Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _isHovered
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFFE5E7EB),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_rounded,
                size: 13,
                color: _isHovered
                    ? const Color(0xFFB45309)
                    : const Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 4),
              Text(
                widget.tag,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: _isHovered
                      ? const Color(0xFF92400E)
                      : const Color(0xFF4B5563),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Inventory Tracking Card ──────────────────────────────────────────────────

class _InventoryTrackingCard extends StatelessWidget {
  const _InventoryTrackingCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const amber = Color(0xFFB45309);
    const amberLight = Color(0xFFFEF3C7);
    const amberBorder = Color(0xFFFCD34D);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? amberLight : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? amberBorder : const Color(0xFFD1D5DB),
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: amber.withValues(alpha: 0.10),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: selected
                        ? amber.withValues(alpha: 0.12)
                        : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: selected ? amber : const Color(0xFF6B7280),
                  ),
                ),
                const Spacer(),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? amber : Colors.transparent,
                    border: Border.all(
                      color: selected ? amber : const Color(0xFFD1D5DB),
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(Icons.check, size: 11, color: Colors.white)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected
                    ? const Color(0xFF78350F)
                    : const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              description,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: selected
                    ? const Color(0xFF92400E)
                    : const Color(0xFF6B7280),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VariantInventoryMatrix extends StatefulWidget {
  const _VariantInventoryMatrix({
    required this.colors,
    required this.sizes,
    required this.stagedVariants,
    required this.getColorDot,
    required this.findVariant,
    required this.onVariantChanged,
  });

  final List<String> colors;
  final List<String> sizes;
  final List<StagedVariantItem> stagedVariants;
  final Color Function(String colorName) getColorDot;
  final StagedVariantItem? Function(String color, String size) findVariant;
  final VoidCallback onVariantChanged;

  @override
  State<_VariantInventoryMatrix> createState() =>
      _VariantInventoryMatrixState();
}

class _VariantInventoryMatrixState extends State<_VariantInventoryMatrix> {
  final ScrollController _scrollController = ScrollController();
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _hasOverflow = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final maxScroll = pos.maxScrollExtent;
    final px = pos.pixels;
    final canLeft = px > 2.0;
    final canRight = px < maxScroll - 2.0;
    if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = canLeft;
        _canScrollRight = canRight;
      });
    }
  }

  void _scrollLeft(double colWidth) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset - colWidth * 2).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  void _scrollRight(double colWidth) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + colWidth * 2).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildCell(StagedVariantItem? v, {required double width}) {
    if (v == null) {
      return Container(
        width: width,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Text('—', style: TextStyle(color: Color(0xFFCBD5E1))),
      );
    }

    if (!v.isEnabled) {
      return InkWell(
        key: ValueKey('enable_matrix_${v.color}_${v.size}'),
        onTap: () {
          setState(() {
            v.isEnabled = true;
          });
          widget.onVariantChanged();
        },
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: width,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '—',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF94A3B8),
                ),
              ),
              const SizedBox(width: 3),
              Tooltip(
                message: 'Click to enable variant',
                child: Icon(
                  Icons.add_circle_outline,
                  size: 13,
                  color: const Color(0xFFB45309).withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      width: width,
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('matrix_stock_${v.color}_${v.size}'),
              controller: v.stockController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E293B),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  vertical: 4,
                  horizontal: 1,
                ),
                border: InputBorder.none,
                hintText: '0',
                hintStyle: TextStyle(color: Color(0xFF9CA3AF)),
              ),
              onChanged: (val) {
                final qty = int.tryParse(val.trim()) ?? 0;
                v.openingStock = qty < 0 ? 0 : qty;
                widget.onVariantChanged();
              },
            ),
          ),
          Tooltip(
            message: 'Disable (Not sold)',
            child: InkWell(
              key: ValueKey('disable_matrix_${v.color}_${v.size}'),
              onTap: () {
                setState(() {
                  v.isEnabled = false;
                });
                widget.onVariantChanged();
              },
              borderRadius: BorderRadius.circular(4),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.remove_circle_outline,
                  size: 14,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.colors.isEmpty || widget.sizes.isEmpty) {
      return const SizedBox.shrink();
    }

    const double colorColWidth = 96.0;
    const double headerHeight = 38.0;
    const double rowHeight = 48.0;
    const double minColWidth = 72.0;
    const double maxColWidth = 100.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        // Remaining width after sticky color column and vertical separator (1px)
        final availableSizeArea = (availableWidth - colorColWidth - 1.0).clamp(
          0.0,
          double.infinity,
        );
        final nSizes = widget.sizes.length;

        final double equalWidth = nSizes > 0
            ? availableSizeArea / nSizes
            : minColWidth;
        final bool overflow = equalWidth < minColWidth;
        final double colWidth = overflow
            ? minColWidth
            : equalWidth.clamp(minColWidth, maxColWidth);
        final double totalSizesWidth = nSizes * colWidth;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final pos = _scrollController.position;
          final maxScroll = pos.maxScrollExtent;
          final px = pos.pixels;
          final canLeft = px > 2.0;
          final canRight = maxScroll > 2.0 && px < maxScroll - 2.0;
          final hasOf = maxScroll > 2.0 || overflow;
          if (canLeft != _canScrollLeft ||
              canRight != _canScrollRight ||
              hasOf != _hasOverflow) {
            setState(() {
              _canScrollLeft = canLeft;
              _canScrollRight = canRight;
              _hasOverflow = hasOf;
            });
          }
        });

        final showCue = _hasOverflow || overflow;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top overflow navigation cue (Shown only when overflow exists)
            if (showCue) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 15,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${widget.sizes.length} sizes selected • Scroll to view all →',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                    const Spacer(),
                    // Left Chevron button
                    InkWell(
                      key: const ValueKey('matrix_scroll_left_btn'),
                      onTap: _canScrollLeft
                          ? () => _scrollLeft(colWidth)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _canScrollLeft
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFFE2E8F0),
                          ),
                          borderRadius: BorderRadius.circular(4),
                          color: _canScrollLeft
                              ? Colors.white
                              : const Color(0xFFF8FAFC),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 16,
                          color: _canScrollLeft
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Right Chevron button
                    InkWell(
                      key: const ValueKey('matrix_scroll_right_btn'),
                      onTap: _canScrollRight
                          ? () => _scrollRight(colWidth)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _canScrollRight
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFFE2E8F0),
                          ),
                          borderRadius: BorderRadius.circular(4),
                          color: _canScrollRight
                              ? Colors.white
                              : const Color(0xFFF8FAFC),
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: _canScrollRight
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Main Matrix Table Container
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Sticky First Column (Color / Size)
                    Container(
                      width: colorColWidth,
                      decoration: const BoxDecoration(
                        border: Border(
                          right: BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header cell
                          Container(
                            height: headerHeight,
                            color: const Color(0xFFF8FAFC),
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              'Color \\ Size',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF64748B),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0xFFE2E8F0),
                          ),
                          // Data rows
                          for (int i = 0; i < widget.colors.length; i++) ...[
                            Container(
                              height: rowHeight,
                              color: Colors.white,
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: widget.getColorDot(
                                        widget.colors[i],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.colors[i],
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF1E293B),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (i < widget.colors.length - 1)
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFE2E8F0),
                              ),
                          ],
                          if (showCue) const SizedBox(height: 4),
                        ],
                      ),
                    ),

                    // 2. Horizontally scrollable Size Columns
                    Expanded(
                      child: Stack(
                        children: [
                          Theme(
                            data: Theme.of(context).copyWith(
                              scrollbarTheme: ScrollbarThemeData(
                                thumbColor: WidgetStateProperty.resolveWith((
                                  states,
                                ) {
                                  if (states.contains(WidgetState.hovered) ||
                                      states.contains(WidgetState.dragged)) {
                                    return const Color(0xFFB45309);
                                  }
                                  return const Color(0xFFCBD5E1);
                                }),
                                trackColor: WidgetStateProperty.all(
                                  const Color(0xFFF1F5F9),
                                ),
                                trackBorderColor: WidgetStateProperty.all(
                                  Colors.transparent,
                                ),
                                thickness: WidgetStateProperty.all(4.5),
                                radius: const Radius.circular(3),
                              ),
                            ),
                            child: Scrollbar(
                              controller: _scrollController,
                              thumbVisibility: showCue,
                              trackVisibility: showCue,
                              child: SingleChildScrollView(
                                controller: _scrollController,
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                child: SizedBox(
                                  width: totalSizesWidth,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      // Header row: sizes
                                      Container(
                                        height: headerHeight,
                                        color: const Color(0xFFF8FAFC),
                                        child: Row(
                                          children: [
                                            for (final size in widget.sizes)
                                              SizedBox(
                                                width: colWidth,
                                                child: Center(
                                                  child: Text(
                                                    size,
                                                    style: GoogleFonts.inter(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: const Color(
                                                        0xFF64748B,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: Color(0xFFE2E8F0),
                                      ),
                                      // Rows
                                      for (
                                        int i = 0;
                                        i < widget.colors.length;
                                        i++
                                      ) ...[
                                        Container(
                                          height: rowHeight,
                                          color: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 5,
                                          ),
                                          child: Row(
                                            children: [
                                              for (final size in widget.sizes)
                                                SizedBox(
                                                  width: colWidth,
                                                  child: Center(
                                                    child: _buildCell(
                                                      widget.findVariant(
                                                        widget.colors[i],
                                                        size,
                                                      ),
                                                      width: (colWidth - 6)
                                                          .clamp(64.0, 94.0),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (i < widget.colors.length - 1)
                                          const Divider(
                                            height: 1,
                                            thickness: 1,
                                            color: Color(0xFFE2E8F0),
                                          ),
                                      ],
                                      if (showCue) const SizedBox(height: 4),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Left edge fade (when scrolled right)
                          if (_canScrollLeft && showCue)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: 0,
                              width: 24,
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.centerLeft,
                                      end: Alignment.centerRight,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.92),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Right edge fade (when hidden columns exist to right)
                          if (_canScrollRight && showCue)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              width: 28,
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.centerRight,
                                      end: Alignment.centerLeft,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.95),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Small right-chevron indicator on edge
                          if (_canScrollRight && showCue)
                            Positioned(
                              right: 2,
                              top: (headerHeight - 20) / 2,
                              child: Material(
                                color: Colors.white,
                                shape: const CircleBorder(),
                                elevation: 2,
                                shadowColor: Colors.black26,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => _scrollRight(colWidth),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 14,
                                      color: Color(0xFFB45309),
                                    ),
                                  ),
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
          ],
        );
      },
    );
  }
}
