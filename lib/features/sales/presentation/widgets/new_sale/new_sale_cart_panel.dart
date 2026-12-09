// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

extension _NewSaleCartPanel on _NewSaleViewState {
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
      _updateState(() {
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

    _updateState(() {
      _locationId = loc.id;
    });

    CurrentBusinessService.instance.setCurrentLocationId(loc.id);
    ActiveSaleSession.instance.locationId = loc.id;
    ActiveSaleSession.instance.locationName = loc.name;
    if (businessId != null && businessId.isNotEmpty) {
      unawaited(AppPreferencesService.instance.setCurrentLocationId(businessId, loc.id));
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
          _updateState(() {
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
        AppLogger.warn('NewSaleView', 'Error reloading summaries for location: $e');
      }
    }
  }

  void _onActiveSessionChanged() {
    if (!mounted || _skipSessionPersist) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _skipSessionPersist) return;
      _updateState(() {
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

  void _handleEscapeKey() {
    if (_searchController.text.isNotEmpty) {
      _clearSearch();
    } else {
      if (_keyboardSelectedIndex >= 0) {
        _updateState(() => _keyboardSelectedIndex = -1);
      }
      _searchFocusNode.unfocus();
    }
  }

  void _handleArrowDown() {
    final matches = _displayedMatches;
    if (matches.isEmpty) return;
    _updateState(() {
      if (_keyboardSelectedIndex < matches.length - 1) {
        _keyboardSelectedIndex++;
      }
    });
  }

  void _handleArrowUp() {
    final matches = _displayedMatches;
    if (matches.isEmpty) return;
    _updateState(() {
      if (_keyboardSelectedIndex > 0) {
        _keyboardSelectedIndex--;
      }
    });
  }

  int get _subtotalMinor =>
      MoneyMinor.sum(_cartItems.map((item) => item.totalItemPriceMinor));

  double get _subtotal => MoneyMinor.toMajorDouble(_subtotalMinor);

  bool get _cartHasDecimals {
    return (_quotedDiscountMinor % MoneyMinor.scale != 0) ||
        (_quotedSubtotalMinor % MoneyMinor.scale != 0) ||
        (_taxAmountMinor % MoneyMinor.scale != 0) ||
        (_totalAmountMinor % MoneyMinor.scale != 0);
  }

  int get _taxableSubtotalMinor {
    final taxable = _subtotalMinor - _calculatedDiscountMinor;
    return taxable > 0 ? taxable : 0;
  }

  double get _taxableSubtotal => MoneyMinor.toMajorDouble(_taxableSubtotalMinor);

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

  /// Authoritative server-quoted tax amount in integer minor units.
  int get _taxAmountMinor => _currentQuote?.taxMinor ?? 0;

  /// Authoritative server-quoted tax amount.
  double get _taxAmount => MoneyMinor.toMajorDouble(_taxAmountMinor);

  /// Authoritative total amount in integer minor units.
  int get _totalAmountMinor {
    if (_currentQuote != null &&
        (_currentQuote!.totalMinor > 0 || _taxableSubtotalMinor == 0)) {
      return _currentQuote!.totalMinor;
    }
    final raw = _taxableSubtotalMinor + _taxAmountMinor;
    return raw > 0 ? raw : 0;
  }

  /// Authoritative total amount from server quote if valid, or fallback to taxable subtotal.
  double get _totalAmount => MoneyMinor.toMajorDouble(_totalAmountMinor);

  void _mutateCart(VoidCallback mutation) {
    if (!mounted) return;
    _updateState(mutation);
    _triggerTaxQuote();
  }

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
    _updateState(_clearActiveSaleState);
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
                      _updateState(() {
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
                      _updateState(() => _saleNote = null);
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
}
