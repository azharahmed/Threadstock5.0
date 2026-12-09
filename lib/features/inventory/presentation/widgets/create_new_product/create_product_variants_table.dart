// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductVariantsTable on _CreateNewProductViewState {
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
                    _updateState(() {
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

    _updateState(() {});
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
    _updateState(() {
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
                        _updateState(() {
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
                    _updateState(() {});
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
                  _updateState(() {});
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
                  _updateState(() {});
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
                  _updateState(() {});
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
                _updateState(() {
                  item.isEnabled = false;
                });
              },
            ),
          ),
        ],
      ),
    );
  }
}
