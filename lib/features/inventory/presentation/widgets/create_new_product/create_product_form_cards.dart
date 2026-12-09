// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductFormCards on _CreateNewProductViewState {
  List<String> get _availableSuggestions {
    final selectedLower = _tags.map((t) => t.toLowerCase()).toSet();
    return _mostUsedTags
        .where((t) => !selectedLower.contains(t.toLowerCase()))
        .toList();
  }

  String get _calculatedGrossMargin {
    final cost = double.tryParse(_costPriceController.text.trim());
    final price = double.tryParse(_retailPriceController.text.trim());
    if (cost == null || price == null || price <= 0) {
      return '—';
    }
    final margin = ((price - cost) / price) * 100;
    return '${margin.toStringAsFixed(2)}%';
  }

  void _onScroll() {
    final scrolled =
        _scrollController.hasClients && _scrollController.offset > 8;
    if (scrolled != _isScrolled) {
      _updateState(() {
        _isScrolled = scrolled;
      });
    }
  }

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

  void _resetForm({bool clearContextOptions = false}) {
    _updateState(() {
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

  bool _matchesProviderBusiness(
    String? providerBusinessId,
    String? expectedBusinessId,
  ) {
    if (expectedBusinessId != null && expectedBusinessId.isNotEmpty) {
      return providerBusinessId == expectedBusinessId;
    }
    return true;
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
      _updateState(() {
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
        _updateState(() => _isLoadingCategories = false);
      }
    }
  }

  Future<void> _loadLocations() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    _updateState(() {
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
      _updateState(() {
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
        _updateState(() {
          _isLoadingLocations = false;
        });
      }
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
        _updateState(() {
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
              if (_nameError != null) _updateState(() => _nameError = null);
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
                  onChanged: (_) => _updateState(() {}),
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
    _updateState(() {
      _tags.add(trimmed);
    });
  }

  void _removeTag(String tag) {
    _updateState(() {
      _tags.remove(tag);
    });
  }
}
