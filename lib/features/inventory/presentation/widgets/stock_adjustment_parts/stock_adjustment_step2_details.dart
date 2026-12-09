// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../stock_adjustment_view.dart';

extension _StockAdjustmentStep2Details on StockAdjustmentViewState {
  List<String> get _currentReasons {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return StockAdjustmentViewState._addReasons;
      case StockAdjustmentType.remove:
        return StockAdjustmentViewState._removeReasons;
      case StockAdjustmentType.correct:
        return StockAdjustmentViewState._correctReasons;
    }
  }

  // 3. Main Form Card
  Widget _buildAdjustmentFormCard() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_currentStep == 1) _buildStep1SelectProduct(),
            if (_currentStep == 2) _buildStep2AdjustDetails(),
            if (_currentStep == 3) _buildStep3ReviewAndConfirm(),
            const SizedBox(height: 26),
            _buildFormNavigationButtons(),
          ],
        ),
      ),
    );
  }

  // Step 2: Adjust Details
  Widget _buildStep2AdjustDetails() {
    final otherLocs = _crossLocationStockText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Current Stock Pill & Location
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE9E0D3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Current Available Stock',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                        const SizedBox(width: 4),
                        ThreadStockTooltip.fromKey(
                          TooltipKey.availableStock,
                          child: const Icon(
                            Icons.info_outline_rounded,
                            size: 13,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    if (_isBalanceLoading)
                      Text(
                        'Loading...',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      )
                    else if (_balanceFetchError != null)
                      Row(
                        children: [
                          Text(
                            'Unable to load stock',
                            style: GoogleFonts.inter(
                              fontSize: 14,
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
                      )
                    else
                      Text(
                        '$_currentStock units',
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    if (otherLocs != null && otherLocs.isNotEmpty) ...[
                      const SizedBox(height: 2),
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
              if (_selectedVariant != null) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatVariantTitle(_selectedVariant),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      Text(
                        'SKU: ${_selectedVariant!.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Stock Location Selection
        Text(
          'Stock Location *',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const ValueKey('location_dropdown'),
          value: _selectedLocation?.id,
          style: ThreadStockTheme.formText(),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          hint: Text(
            'Select stock location',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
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
          items: _locations
              .where(
                (loc) =>
                    loc.id != 'all' &&
                    loc.id != 'none' &&
                    loc.name != 'All Locations',
              )
              .map(
                (loc) => DropdownMenuItem(
                  value: loc.id,
                  child: Text(
                    loc.name,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) {
              final found = _locations.where((l) => l.id == val).firstOrNull;
              if (found != null) {
                _onLocationChanged(found);
              }
            }
          },
        ),
        const SizedBox(height: 20),

        // Adjustment Type Selection
        Text(
          'Adjustment Type *',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 500;
            if (isNarrow) {
              return Column(
                children: [
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.add,
                    prefix: '+ ',
                    title: 'Add Stock',
                    subtitle: 'Restock / Returns',
                    icon: Icons.add_circle_outline_rounded,
                    activeBorder: const Color(0xFF16A34A),
                    activeBg: const Color(0xFFF0FDF4),
                    activeText: const Color(0xFF15803D),
                  ),
                  const SizedBox(height: 8),
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.remove,
                    prefix: '- ',
                    title: 'Remove Stock',
                    subtitle: 'Shrinkage / Damage',
                    icon: Icons.remove_circle_outline_rounded,
                    activeBorder: const Color(0xFFDC2626),
                    activeBg: const Color(0xFFFEF2F2),
                    activeText: const Color(0xFFB91C1C),
                  ),
                  const SizedBox(height: 8),
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.correct,
                    prefix: '',
                    title: 'Correct Quantity',
                    subtitle: 'Physical Audit Count',
                    icon: Icons.tune_rounded,
                    activeBorder: const Color(0xFF2563EB),
                    activeBg: const Color(0xFFEFF6FF),
                    activeText: const Color(0xFF1D4ED8),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.add,
                    prefix: '+ ',
                    title: 'Add Stock',
                    subtitle: 'Restock / Returns',
                    icon: Icons.add_circle_outline_rounded,
                    activeBorder: const Color(0xFF16A34A),
                    activeBg: const Color(0xFFF0FDF4),
                    activeText: const Color(0xFF15803D),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.remove,
                    prefix: '- ',
                    title: 'Remove Stock',
                    subtitle: 'Shrinkage / Damage',
                    icon: Icons.remove_circle_outline_rounded,
                    activeBorder: const Color(0xFFDC2626),
                    activeBg: const Color(0xFFFEF2F2),
                    activeText: const Color(0xFFB91C1C),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.correct,
                    prefix: '',
                    title: 'Correct Quantity',
                    subtitle: 'Physical Audit Count',
                    icon: Icons.tune_rounded,
                    activeBorder: const Color(0xFF2563EB),
                    activeBg: const Color(0xFFEFF6FF),
                    activeText: const Color(0xFF1D4ED8),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Quantity Entry
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _adjustmentType == StockAdjustmentType.correct
                        ? 'Actual Counted / New Quantity'
                        : 'Quantity *',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (_adjustmentType != StockAdjustmentType.correct) ...[
                        IconButton(
                          onPressed: _quantity > 1
                              ? () {
                                  _updateState(() {
                                    _quantity--;
                                    _quantityController.text = '$_quantity';
                                  });
                                }
                              : null,
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 22,
                          ),
                          color: const Color(0xFF865D36),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: KeyedSubtree(
                          key: const ValueKey('adjustment_qty_input'),
                          child: TextFormField(
                            key: ValueKey('input_${_adjustmentType.name}'),
                            controller: _quantityController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign:
                                _adjustmentType == StockAdjustmentType.correct
                                ? TextAlign.left
                                : TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF181513),
                            ),
                            decoration: InputDecoration(
                              hintText: '0',
                              hintStyle: GoogleFonts.inter(
                                color: const Color(0xFF9CA3AF),
                                fontSize: 14,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: _isRemoveExceedingStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD1D5DB),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: _isRemoveExceedingStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF865D36),
                                  width: 1.5,
                                ),
                              ),
                              isDense: true,
                            ),
                            onChanged: (val) {
                              final parsed = int.tryParse(val.trim()) ?? 0;
                              _updateState(() {
                                if (_adjustmentType ==
                                    StockAdjustmentType.correct) {
                                  _targetQuantity = parsed;
                                } else {
                                  _quantity = parsed;
                                }
                              });
                            },
                          ),
                        ),
                      ),
                      if (_adjustmentType != StockAdjustmentType.correct) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () {
                            _updateState(() {
                              _quantity++;
                              _quantityController.text = '$_quantity';
                            });
                          },
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 22,
                          ),
                          color: const Color(0xFF865D36),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ],
                  ),
                  if (_isRemoveExceedingStock) ...[
                    const SizedBox(height: 4),
                    Text(
                      'You cannot remove more than the available stock.',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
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
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stock Calculation Preview',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF8F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ThreadStockTooltip(
                          title: 'New Available Stock',
                          description:
                              'Calculated sellable balance that will take effect upon confirmation.',
                          icon: Icons.inventory_2_outlined,
                          accent: TooltipAccent.inventory,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'New Available:',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 12,
                                color: Color(0xFF9CA3AF),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          (_quantity > 0 ||
                                  _adjustmentType ==
                                      StockAdjustmentType.correct)
                              ? '$_expectedStock units'
                              : '$_currentStock units',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _isRemoveExceedingStock
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF181513),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Reason Dropdown (Context-aware)
        ThreadStockTooltip(
          title: 'Adjustment Reason',
          description:
              'Classifies the inventory movement for audit trails and accounting logs.',
          icon: Icons.category_outlined,
          accent: TooltipAccent.inventory,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Reason *',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.info_outline_rounded,
                size: 12,
                color: Color(0xFF9CA3AF),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const ValueKey('reason_dropdown'),
          value: _selectedReason,
          style: ThreadStockTheme.formText(),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          hint: Text(
            'Select reason',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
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
          items: _currentReasons
              .map(
                (r) => DropdownMenuItem(
                  value: r,
                  child: Text(
                    r,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) _updateState(() => _selectedReason = val);
          },
        ),
        const SizedBox(height: 16),

        // Reference (Optional)
        Text(
          'Reference Number / PO / Audit ID (Optional)',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _refController,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'e.g. AUD-2026-09 or PO-8831',
            hintStyle: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF9CA3AF),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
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
        ),
        const SizedBox(height: 16),

        // Notes (Optional)
        Text(
          'Notes (Optional)',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _notesController,
          maxLines: 2,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Add context or explanation for this adjustment...',
            hintStyle: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF9CA3AF),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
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
        ),
      ],
    );
  }

  Widget _buildAdjustmentTypeCard({
    required StockAdjustmentType type,
    required String title,
    String prefix = '',
    required String subtitle,
    required IconData icon,
    required Color activeBorder,
    required Color activeBg,
    required Color activeText,
  }) {
    final isSelected = _adjustmentType == type;

    return Material(
      color: isSelected ? activeBg : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? activeBorder : const Color(0xFFD1D5DB),
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          _updateState(() {
            _adjustmentType = type;
            _activeOperationId = null;
            if (_selectedReason != null &&
                !_currentReasons.contains(_selectedReason)) {
              _selectedReason = null;
            }
            if (type == StockAdjustmentType.correct) {
              _targetQuantity = _currentStock;
              _quantityController.text = '$_targetQuantity';
            } else {
              _quantityController.text = _quantity > 0 ? '$_quantity' : '';
            }
          });
        },
        hoverColor: const Color(0xFFFAF3EC),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? activeText : const Color(0xFF6B7280),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (prefix.isNotEmpty)
                          Text(
                            prefix,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? activeText
                                  : const Color(0xFF181513),
                            ),
                          ),
                        Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? activeText
                                : const Color(0xFF181513),
                          ),
                          maxLines: 1,
                        ),
                      ],
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        color: const Color(0xFF6B7280),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
