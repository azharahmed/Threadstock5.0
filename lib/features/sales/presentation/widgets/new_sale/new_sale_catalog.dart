// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

extension _NewSaleCatalog on _NewSaleViewState {
  Future<void> _loadProducts() async {
    if (!mounted) return;
    final actor = AuthService.authGeneration;
    _updateState(() {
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
          _updateState(() {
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
        AppLogger.warn('NewSaleView', 'Error loading locations: $e');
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
          _updateState(() {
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
            final pendingPaths = <String, String>{};
            const chunkSize = 50;
            for (var i = 0; i < productIds.length; i += chunkSize) {
              final chunk = productIds.sublist(
                i,
                i + chunkSize > productIds.length
                    ? productIds.length
                    : i + chunkSize,
              );
              final mediaRows = await sb
                  .from('product_media')
                  .select('product_id, storage_path, is_primary')
                  .inFilter('product_id', chunk)
                  .order('is_primary', ascending: false)
                  .limit(500);
              for (final row in mediaRows as List) {
                final pid = row['product_id'] as String?;
                final sp = row['storage_path'] as String?;
                if (pid != null &&
                    sp != null &&
                    sp.isNotEmpty &&
                    !productImages.containsKey(pid) &&
                    !pendingPaths.containsKey(pid)) {
                  pendingPaths[pid] = sp;
                }
              }
            }
            if (pendingPaths.isNotEmpty) {
              final signedUrls = await SignedMediaUrlService.instance
                  .resolveUrls(
                    client: sb,
                    storagePaths: pendingPaths.values,
                  );
              for (final entry in pendingPaths.entries) {
                final url = signedUrls[entry.value];
                if (url != null && url.isNotEmpty) {
                  productImages[entry.key] = url;
                }
              }
            }
          }
        }
      } catch (e) {
        AppLogger.warn('NewSaleView', 'media lookup fallback: $e');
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
        _updateState(() {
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
        _updateState(() {
          _isLoadingProducts = false;
          _productsError = e.toString();
          _catalogState = SaleCatalogState.error;
        });
      }
    }
  }

  void _onSearchChanged(String text) {
    final currentSeq = ++_searchSequence;
    _searchDebounceTimer?.cancel();
    if (text.trim().isEmpty) {
      _executeSearch(query: '', sequence: currentSeq);
      return;
    }
    _updateState(() {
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

    _updateState(() {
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
              _updateState(() => _selectedCategory = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Collection',
            value: _selectedCollection,
            options: _availableCollections,
            onSelected: (val) {
              _updateState(() => _selectedCollection = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Color',
            value: _selectedColor,
            options: _availableColors,
            onSelected: (val) {
              _updateState(() => _selectedColor = val);
              _onFilterChanged();
            },
          ),
          const SizedBox(width: 8),
          _buildFilterDropdown(
            label: 'Size',
            value: _selectedSize,
            options: _availableSizes,
            onSelected: (val) {
              _updateState(() => _selectedSize = val);
              _onFilterChanged();
            },
          ),
          if (hasActiveFilter) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: () {
                _updateState(() {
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
              _updateState(() => _selectedSort = val);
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
                  onTap: () => _updateState(() => _isGridView = true),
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
                  onTap: () => _updateState(() => _isGridView = false),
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
                _updateState(() {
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
}
