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

part 'create_new_product/create_product_models.dart';
part 'create_new_product/create_product_widgets.dart';
part 'create_new_product/create_product_persistence.dart';
part 'create_new_product/create_product_media.dart';
part 'create_new_product/create_product_variants.dart';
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


// ── Inventory Tracking Card ──────────────────────────────────────────────────


