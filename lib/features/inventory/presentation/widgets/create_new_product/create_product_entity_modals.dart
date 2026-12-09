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
}
