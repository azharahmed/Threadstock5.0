// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../stock_adjustment_view.dart';

extension _StockAdjustmentStep1Product on StockAdjustmentViewState {
  Future<void> _onProductSelected(Product product) async {
    _updateState(() {
      _selectedProduct = product;
      _selectedVariant = null;
      _activeOperationId = null;
      _variants = [];
      _isLoading = true;
      _errorMessage = null;
      _successData = null;
    });

    try {
      await _loadVariantsForProduct(product.id);
      await _refreshBalance();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      if (mounted) {
        _updateState(() => _isLoading = false);
      }
    }
  }

  List<Product> get _filteredProducts {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return _products;
    return _products.where((p) {
      final nameMatches = p.name.toLowerCase().contains(q);
      final summary = _summaries[p.id];
      final skuMatches =
          summary?.variants.any(
            (v) =>
                v.sku.toLowerCase().contains(q) ||
                (v.barcode != null && v.barcode!.toLowerCase().contains(q)),
          ) ??
          false;
      return nameMatches || skuMatches;
    }).toList();
  }

  String _formatVariantTitle(ProductVariant? v) {
    if (v == null) return '—';
    final parts = [
      if (v.color != null && v.color!.trim().isNotEmpty) v.color!.trim(),
      if (v.size != null && v.size!.trim().isNotEmpty) v.size!.trim(),
      if (v.material != null && v.material!.trim().isNotEmpty)
        v.material!.trim(),
    ];
    if (parts.isNotEmpty) {
      return parts.join(' / ');
    }
    return 'Default Variant';
  }

  // Step 1: Select Product & Variant
  Widget _buildStep1SelectProduct() {
    final filtered = _filteredProducts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedLocation != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF8F5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE9E0D3)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    const Icon(
                      Icons.storefront_outlined,
                      size: 16,
                      color: Color(0xFF865D36),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Adjustment Location: ',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                          TextSpan(
                            text: _selectedLocation!.name,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Text(
                  'Balances reflect this location only',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF865D36),
                  ),
                ),
              ],
            ),
          ),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'Select Product & Variant',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
            Text(
              '${_products.length} products available',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF6B7280),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Search Field
        TextField(
          controller: _searchController,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Search by product name, SKU or barcode...',
            hintStyle: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
            prefixIcon: const Icon(
              Icons.search_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    onPressed: () {
                      _searchController.clear();
                      _updateState(() {});
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            filled: true,
            fillColor: const Color(0xFFFAF8F5),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
          onChanged: (_) => _updateState(() {}),
        ),
        const SizedBox(height: 14),

        // Product Cards List
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 260,
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No products match your search.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (ctx, i) {
                      final prod = filtered[i];
                      final isSelected = _selectedProduct?.id == prod.id;
                      return _buildProductCard(prod, isSelected);
                    },
                  ),
          ),
        ),
        const SizedBox(height: 20),

        // Variant Selector Section
        if (_selectedProduct != null) ...[
          Text(
            'Select Variant',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 8),
          if (_variants.isEmpty)
            Material(
              color: const Color(0xFFFAF8F5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'No variants found for this product.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ),
            )
          else if (_variants.length == 1)
            _buildSingleVariantCard(_variants.first)
          else
            _buildMultiVariantSelector(),
        ],
      ],
    );
  }

  Widget _buildProductCard(Product prod, bool isSelected) {
    final summary = _summaries[prod.id];
    final primarySku =
        summary?.variants.firstOrNull?.sku ??
        (prod.id.length >= 8 ? prod.id.substring(0, 8) : prod.id);
    final variantCount = summary?.variantCount ?? 1;
    final totalStock = summary?.availableQty ?? 0;
    final mediaItems = ProductMediaRepository.instance.getMediaForProduct(
      prod.id,
    );
    final primaryImg = mediaItems.isNotEmpty
        ? (mediaItems.first.remoteUrl ?? mediaItems.first.path)
        : null;

    return Material(
      color: isSelected ? const Color(0xFFFDF8F3) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? const Color(0xFF865D36) : const Color(0xFFE5E7EB),
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _onProductSelected(prod),
        hoverColor: const Color(0xFFFAF3EC),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              // Thumbnail / Icon
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 42,
                  height: 42,
                  color: const Color(0xFFFBF4EB),
                  child: primaryImg != null
                      ? SafeImage(
                          source: primaryImg,
                          fallbackIcon: Icons.checkroom_outlined,
                          iconColor: const Color(0xFF865D36),
                          fit: BoxFit.cover,
                        )
                      : const Icon(
                          Icons.checkroom_outlined,
                          size: 20,
                          color: Color(0xFF865D36),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      prod.name,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'SKU: $primarySku',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            variantCount > 1
                                ? '$variantCount variants'
                                : 'Single SKU',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF4B5563),
                            ),
                          ),
                        ),
                        Text(
                          'Stock: $totalStock units',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: totalStock > 0
                                ? const Color(0xFF15803D)
                                : const Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF865D36),
                  size: 20,
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9CA3AF),
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSingleVariantCard(ProductVariant v) {
    final title = _formatVariantTitle(v);
    final stock = _variantStockMap[v.id] ?? _currentStock;
    final otherLocs = _crossLocationStockText;

    Widget stockTextWidget;
    if (_isBalanceLoading) {
      stockTextWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: Color(0xFF865D36),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            'Loading stock...',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B7280),
            ),
          ),
        ],
      );
    } else if (_balanceFetchError != null) {
      stockTextWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Unable to load stock',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFDC2626),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: _refreshBalance,
            child: Text(
              'Retry',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF865D36),
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      );
    } else {
      stockTextWidget = Text(
        'Available: $stock units',
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: stock > 0 ? const Color(0xFF15803D) : const Color(0xFF6B7280),
        ),
      );
    }

    return Material(
      color: const Color(0xFFFDF8F3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFF865D36), width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const Icon(
              Icons.style_outlined,
              size: 20,
              color: Color(0xFF865D36),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'SKU: ${v.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      stockTextWidget,
                    ],
                  ),
                  if (otherLocs != null && otherLocs.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Other locations: $otherLocs',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF865D36),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: Color(0xFF865D36),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMultiVariantSelector() {
    final otherLocs = _crossLocationStockText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFD1D5DB)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedVariant?.id,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(8),
                itemHeight: null,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF6B7280),
                ),
                selectedItemBuilder: (context) {
                  return _variants.map((v) {
                    final title = _formatVariantTitle(v);
                    final stock = _variantStockMap[v.id] ?? 0;
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$title  •  SKU: ${v.sku}  •  Available: $stock',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList();
                },
                items: _variants.map((v) {
                  final title = _formatVariantTitle(v);
                  final stock = _variantStockMap[v.id] ?? 0;
                  final isItemSel = _selectedVariant?.id == v.id;
                  return DropdownMenuItem<String>(
                    value: v.id,
                    child: Material(
                      color: isItemSel
                          ? const Color(0xFFFAF5EE)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        tileColor: Colors.transparent,
                        selectedTileColor: const Color(0xFFFAF5EE),
                        hoverColor: const Color(0xFFFAF3EC),
                        selected: isItemSel,
                        title: Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              'SKU: ${v.sku}',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Available: $stock',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: stock > 0
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFF9CA3AF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    final found = _variants.firstWhere((v) => v.id == val);
                    _updateState(() {
                      _selectedVariant = found;
                      _activeOperationId = null;
                    });
                    _refreshBalance();
                  }
                },
              ),
            ),
          ),
        ),
        if (_balanceFetchError != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Unable to load stock',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDC2626),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _refreshBalance,
                child: Text(
                  'Retry',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF865D36),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (otherLocs != null && otherLocs.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Other locations: $otherLocs',
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF865D36),
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }
}
