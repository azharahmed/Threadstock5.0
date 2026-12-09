// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

extension _CreateProductVariants on _CreateNewProductViewState {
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
    _updateState(() {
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

    _updateState(() {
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
      _updateState(() {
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

      _updateState(() {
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
            _updateState(() {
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

      _updateState(() {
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
            _updateState(() {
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

  void _generateSku() {
    final generated = SkuGeneratorService.generateBaseSku(
      brandName: _selectedBrand,
      productName: _nameController.text.trim(),
    );
    _updateState(() {
      _skuController.text = generated;
      if (_skuError != null) _skuError = null;
    });
    _cascadeBaseSkuToVariants(forceAll: false);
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
                                _updateState(() => _skuError = null);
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
                        if (_skuError != null) _updateState(() => _skuError = null);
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
            onChanged: (_) => _updateState(() {}),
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
                  onTap: () => _updateState(() => _trackStockLevels = true),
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
                  onTap: () => _updateState(() => _trackStockLevels = false),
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
                        onChanged: (_) => _updateState(() {}),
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
                        onChanged: (_) => _updateState(() {}),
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
    final sortedAllSizes = _CreateNewProductViewState._sortSizes(allSizes);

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
                            _updateState(() {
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
                            _updateState(() {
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
                              onChanged: (_) => _updateState(() {}),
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
                              onChanged: (_) => _updateState(() {}),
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
                            _updateState(() {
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
                            _updateState(() {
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
                              _updateState(() => _stagedVariants.clear()),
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
                                _updateState(() {});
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
                                _updateState(() {});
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
                        onVariantChanged: () => _updateState(() {}),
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
    return _CreateNewProductViewState._sortSizes(sizes);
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
