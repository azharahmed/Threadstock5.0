// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductEntityModals on _CreateNewProductViewState {
  void _onBrandProviderChanged() {
    if (!mounted) return;
    if (!_matchesProviderBusiness(
      _brandProvider.currentBusinessId,
      _effectiveBusinessId,
    )) {
      return;
    }
    _updateState(() {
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
    _updateState(() {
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
      _updateState(() {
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
        _updateState(() => _isLoadingBrands = false);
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
    _updateState(() {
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
      _updateState(() {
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
        _updateState(() => _isLoadingCollections = false);
      }
    }
  }

  Future<void> _loadSuppliers() async {
    final businessId = _effectiveBusinessId;
    final businessGeneration = _businessContextGeneration;
    _updateState(() => _isLoadingSuppliers = true);
    try {
      final list = await _supplierRepository.getSuppliers(
        businessId: businessId,
      );
      if (!mounted ||
          businessGeneration != _businessContextGeneration ||
          businessId != _effectiveBusinessId) {
        return;
      }
      _updateState(() {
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
        _updateState(() => _isLoadingSuppliers = false);
      }
    }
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
                        _updateState(() {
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
            _updateState(() {
              _selectedBrandId = matched.id;
              _selectedBrand = matched.name;
              _brandError = null;
            });
          },
        ),
      ),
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
            _updateState(() {
              _selectedCategoryId = matched.id;
              _selectedCategory = matched.name;
              _categoryError = null;
            });
          },
        ),
      ),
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
              _updateState(() {
                _selectedCollectionId = null;
                _selectedCollection = null;
              });
              return;
            }
            final matched = _collections.firstWhere((c) => c.id == val);
            _updateState(() {
              _selectedCollectionId = matched.id;
              _selectedCollection = matched.name;
            });
          },
        ),
      ),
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
              _updateState(() {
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

  void _showAddBrandModal() {
    final brandController = TextEditingController();
    String? modalError;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return DialogControllerScope(
          onDispose: brandController.dispose,
          child: StatefulBuilder(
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
                          _updateState(() {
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
                            _updateState(() {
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
        ),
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
        return DialogControllerScope(
          onDispose: categoryController.dispose,
          child: StatefulBuilder(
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
                          _updateState(() {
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
                            _updateState(() {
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
        ),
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
        return DialogControllerScope(
          onDispose: () {
            nameController.dispose();
            seasonController.dispose();
          },
          child: StatefulBuilder(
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
                            _updateState(() {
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
        ),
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
        return DialogControllerScope(
          onDispose: () {
            supplierController.dispose();
            emailController.dispose();
            phoneController.dispose();
          },
          child: StatefulBuilder(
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
                          _updateState(() {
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
                            _updateState(() {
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
        ),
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
        return DialogControllerScope(
          onDispose: locationController.dispose,
          child: StatefulBuilder(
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
                          _updateState(() {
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
                            _updateState(() {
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
        ),
        );
      },
    );
  }

  void _showAddTagDialog() {
    final tagCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => DialogControllerScope(
        onDispose: tagCtrl.dispose,
        child: AlertDialog(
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
      ),
    );
  }
}
