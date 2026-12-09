// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../stock_adjustment_view.dart';

extension _StockAdjustmentStep3Summary on StockAdjustmentViewState {
  Future<void> _onLocationChanged(StockLocation newLoc) async {
    if (_selectedLocation?.id == newLoc.id) return;

    _updateState(() {
      _selectedLocation = newLoc;
      _activeOperationId = null;
      _isBalanceLoading = true;
      _balanceFetchError = null;
      _currentStock = 0;
      _targetQuantity = 0;
    });

    try {
      final newSummaries = await _inventoryRepo.getProductInventorySummaries(
        locationId: newLoc.id,
      );

      if (_selectedProduct != null) {
        await _loadVariantsForProduct(
          _selectedProduct!.id,
          targetVariantId: _selectedVariant?.id,
        );
      }

      await _refreshBalance();

      if (mounted) {
        _updateState(() {
          _summaries = newSummaries;
          _isBalanceLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        _updateState(() {
          _isBalanceLoading = false;
          _balanceFetchError = 'Unable to load stock';
          _errorMessage = 'Unable to load stock for ${newLoc.name}';
        });
      }
      AppLogger.warn('StockAdjustmentView', 'Error switching location: $e');
    }
  }

  Future<void> _refreshBalance() async {
    if (_selectedVariant == null || _selectedLocation == null) {
      _currentStock = 0;
      _targetQuantity = 0;
      return;
    }
    _updateState(() {
      _isBalanceLoading = true;
      _balanceFetchError = null;
    });
    try {
      final balances = await _inventoryRepo.getVariantBalances(
        variantId: _selectedVariant!.id,
        locationId: _selectedLocation!.id,
        throwOnError: true,
      );
      if (mounted) {
        _updateState(() {
          _isBalanceLoading = false;
          _currentStock = balances['available'] ?? 0;
          _variantStockMap[_selectedVariant!.id] = _currentStock;
          if (_adjustmentType == StockAdjustmentType.correct &&
              _targetQuantity == 0) {
            _targetQuantity = _currentStock;
            _quantityController.text = '$_targetQuantity';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        _updateState(() {
          _isBalanceLoading = false;
          _balanceFetchError = 'Unable to load stock';
        });
      }
      AppLogger.warn('StockAdjustmentView', 'Error refreshing balance: $e');
    }
  }

  String? get _crossLocationStockText {
    if (_selectedProduct == null || _selectedLocation == null) return null;
    final productCross = _crossLocationStockMap[_selectedProduct!.id];
    if (productCross == null || productCross.isEmpty) return null;

    final otherLocEntries = productCross.entries
        .where((e) => e.key != _selectedLocation!.id && e.value > 0)
        .toList();
    if (otherLocEntries.isEmpty) return null;

    final parts = otherLocEntries.map((e) {
      final loc = _locations.where((l) => l.id == e.key).firstOrNull;
      final name = loc?.name ?? 'Other location';
      return '$name — ${e.value} units';
    }).toList();

    return parts.join(', ');
  }

  int get _delta {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return _quantity;
      case StockAdjustmentType.remove:
        return -_quantity;
      case StockAdjustmentType.correct:
        return _targetQuantity - _currentStock;
    }
  }

  int get _expectedStock {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return _currentStock + _quantity;
      case StockAdjustmentType.remove:
        return max(0, _currentStock - _quantity);
      case StockAdjustmentType.correct:
        return max(0, _targetQuantity);
    }
  }

  bool get _isFormValid {
    if (_isBalanceLoading || _balanceFetchError != null) {
      return false;
    }
    if (_selectedProduct == null ||
        _selectedVariant == null ||
        _selectedLocation == null) {
      return false;
    }
    if (_adjustmentType == StockAdjustmentType.correct) {
      if (_targetQuantity < 0) return false;
      if (_delta == 0) return false;
    } else {
      if (_quantity <= 0) return false;
      if (_isRemoveExceedingStock) return false;
    }
    if (_selectedReason == null || _selectedReason!.trim().isEmpty) {
      return false;
    }
    return true;
  }

  String _formatErrorMessage(dynamic error) {
    final str = error.toString().toLowerCase();
    if (str.contains('permission') ||
        str.contains('denied') ||
        str.contains('inventory.adjust')) {
      return 'Permission denied: You do not have permission to adjust inventory.';
    }
    if (str.contains('insufficient') ||
        str.contains('below zero') ||
        str.contains('cannot decrease') ||
        str.contains('cannot reduce')) {
      return 'Insufficient stock: Available balance cannot fall below zero.';
    }
    if (str.contains('variant') &&
        (str.contains('not found') || str.contains('unavailable'))) {
      return 'Variant is unavailable: The selected product variant could not be found.';
    }
    if (str.contains('location') &&
        (str.contains('invalid') || str.contains('not found'))) {
      return 'Location is invalid: Please select an active stock location.';
    }
    if (str.contains('expected_current_qty') ||
        str.contains('concurrency') ||
        str.contains('changed') ||
        str.contains('pt409')) {
      return 'Stock changed concurrently while you were editing. Please review the latest quantity.';
    }
    if (str.contains('idempotency conflict')) {
      return 'Operation conflict: This adjustment operation ID was already executed with different parameters.';
    }
    return error
        .toString()
        .replaceAll('Exception: ', '')
        .replaceAll('StateError: ', '');
  }

  Widget _buildHeaderLocationSelector() {
    if (_locations.isEmpty || _selectedLocation == null) {
      return const SizedBox.shrink();
    }
    final validLocs = _locations
        .where(
          (loc) =>
              loc.id != 'all' &&
              loc.id != 'none' &&
              loc.name != 'All Locations',
        )
        .toList();
    if (validLocs.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: ThreadStockDropdown<String>(
        key: const ValueKey('adjustment_location_dropdown'),
        value: _selectedLocation!.id,
        isBorderless: true,
        prefixIcon: Icons.storefront_outlined,
        menuWidth: 220,
        triggerLabel: (item) => 'Adjustment Location: ${item.title}',
        items: validLocs
            .map(
              (loc) => ThreadStockDropdownItem<String>(
                value: loc.id,
                title: loc.name,
                subtitle: loc.city,
                icon: Icons.storefront_outlined,
              ),
            )
            .toList(),
        onChanged: (locId) {
          if (_lifecycleState == StockAdjustmentLifecycleState.outcomeUncertain) {
            _confirmAbandonUnresolvedOperation(
              onConfirmed: () {
                final loc = _locations.where((l) => l.id == locId).firstOrNull;
                if (loc != null) {
                  _onLocationChanged(loc);
                }
              },
            );
            return;
          }
          final loc = _locations.where((l) => l.id == locId).firstOrNull;
          if (loc != null) {
            _onLocationChanged(loc);
          }
        },
      ),
    );
  }

  // 1. Top Header
  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 650;
        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Stock Adjustment',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Update inventory balances and track stock movements.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildHeaderLocationSelector(),
                  ThreadStockTooltip.fromKey(
                    TooltipKey.stockHistory,
                    child: OutlinedButton.icon(
                      onPressed: widget.onViewHistory,
                      icon: const Icon(Icons.access_time_rounded, size: 15),
                      label: const Text('View Adjustment History'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stock Adjustment',
                    style: GoogleFonts.inter(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Update inventory balances, track stock movements, and record shrinkage accurately.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeaderLocationSelector(),
                const SizedBox(width: 10),
                ThreadStockTooltip.fromKey(
                  TooltipKey.stockHistory,
                  child: OutlinedButton.icon(
                    onPressed: widget.onViewHistory,
                    icon: const Icon(Icons.access_time_rounded, size: 16),
                    label: const Text('View Adjustment History'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  // 2. Step Wizard
  Widget _buildStepWizard() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildStepItem(1, 'Select Product'),
              _buildStepConnector(1),
              _buildStepItem(2, 'Adjustment Details'),
              _buildStepConnector(2),
              _buildStepItem(3, 'Review & Confirm'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepItem(int step, String title) {
    final isActive = _currentStep == step;
    final isDone = _currentStep > step;

    return InkWell(
      onTap: isDone
          ? () {
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) {
                _confirmAbandonUnresolvedOperation(
                  onConfirmed: () => _updateState(() => _currentStep = step),
                );
              } else {
                _updateState(() => _currentStep = step);
              }
            }
          : null,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF865D36)
                    : isDone
                    ? const Color(0xFFFBF4EB)
                    : const Color(0xFFF3F4F6),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isActive
                      ? const Color(0xFF865D36)
                      : isDone
                      ? const Color(0xFF865D36)
                      : const Color(0xFFD1D5DB),
                  width: 1.2,
                ),
              ),
              alignment: Alignment.center,
              child: isDone
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Color(0xFF865D36),
                    )
                  : Text(
                      '$step',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isActive
                            ? Colors.white
                            : const Color(0xFF6B7280),
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: isActive
                    ? FontWeight.w700
                    : (isDone ? FontWeight.w600 : FontWeight.w500),
                color: isActive
                    ? const Color(0xFF181513)
                    : isDone
                    ? const Color(0xFF4B5563)
                    : const Color(0xFF9CA3AF),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepConnector(int afterStep) {
    final isDone = _currentStep > afterStep;
    return Container(
      width: 24,
      height: 1.5,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: isDone ? const Color(0xFF865D36) : const Color(0xFFE5E7EB),
    );
  }

  Widget _buildErrorBanner() {
    final isUncertain =
        _lifecycleState == StockAdjustmentLifecycleState.outcomeUncertain;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: isUncertain ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              isUncertain ? const Color(0xFFFDE68A) : const Color(0xFFFCA5A5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isUncertain
                ? Icons.warning_amber_rounded
                : Icons.error_outline_rounded,
            size: 18,
            color:
                isUncertain ? const Color(0xFFD97706) : const Color(0xFFDC2626),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage!,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: isUncertain
                    ? const Color(0xFF92400E)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
          if (isUncertain) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: _isSubmitting ? null : _performStockAdjustment,
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Retry / Check Status',
                style: GoogleFonts.inter(
                    fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          IconButton(
            onPressed: () => _updateState(() => _errorMessage = null),
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: isUncertain
                  ? const Color(0xFFD97706)
                  : const Color(0xFFDC2626),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessBanner() {
    final data = _successData!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF86EFAC)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 20,
            color: Color(0xFF16A34A),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stock updated successfully',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF15803D),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${data['variant']} (${data['sku']}): ${data['from']} → ${data['to']} units (${data['delta'] >= 0 ? '+' : ''}${data['delta']})',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF166534),
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () {
              _updateState(() {
                _successData = null;
                _quantity = 0;
                _quantityController.clear();
                _activeOperationId = null;
                _currentStep = 1;
              });
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF15803D),
              side: const BorderSide(color: Color(0xFF86EFAC)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            child: const Text('Adjust Another', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // Step 3: Review & Confirm
  Widget _buildStep3ReviewAndConfirm() {
    final delta = _delta;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Review Adjustment',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Please verify the adjustment details below before writing to inventory.',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE9E0D3)),
          ),
          child: Column(
            children: [
              _buildReviewRow('Product', _selectedProduct?.name ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Variant', _formatVariantTitle(_selectedVariant)),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('SKU', _selectedVariant?.sku ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Location', _selectedLocation?.name ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Current Stock', '$_currentStock units'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow(
                'Stock Change',
                '${delta >= 0 ? '+' : ''}$delta units',
                highlightColor: delta < 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF16A34A),
              ),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow(
                'Resulting Available Stock',
                '$_expectedStock units',
                isBold: true,
                highlightColor: const Color(0xFF865D36),
              ),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Reason', _selectedReason ?? '—'),
              if (_refController.text.trim().isNotEmpty) ...[
                const Divider(height: 16, color: Color(0xFFE5E7EB)),
                _buildReviewRow('Reference', _refController.text.trim()),
              ],
              if (_notesController.text.trim().isNotEmpty) ...[
                const Divider(height: 16, color: Color(0xFFE5E7EB)),
                _buildReviewRow('Notes', _notesController.text.trim()),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormNavigationButtons() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (_currentStep > 1)
          OutlinedButton(
            onPressed: () {
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) {
                _confirmAbandonUnresolvedOperation(
                  onConfirmed: () => _updateState(() => _currentStep--),
                );
              } else {
                _updateState(() => _currentStep--);
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF374151),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: const Text('Back'),
          )
        else
          const SizedBox.shrink(),

        if (_currentStep == 1)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: (_selectedProduct != null &&
                    _selectedVariant != null &&
                    _balanceFetchError == null &&
                    !_isBalanceLoading)
                ? () => _updateState(() => _currentStep = 2)
                : null,
            child: const Text('Continue'),
          )
        else if (_currentStep == 2)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: _isFormValid
                ? () => _updateState(() => _currentStep = 3)
                : null,
            child: const Text('Review Adjustment'),
          )
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) ...[
                OutlinedButton(
                  key: const ValueKey('abandon_adjustment_btn'),
                  onPressed: () => _confirmAbandonUnresolvedOperation(
                    onConfirmed: () => _updateState(() => _currentStep = 1),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Abandon & Reset'),
                ),
                const SizedBox(width: 12),
              ],
              ElevatedButton(
                key: const ValueKey('confirm_adjustment_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _lifecycleState ==
                          StockAdjustmentLifecycleState.outcomeUncertain
                      ? const Color(0xFFD97706)
                      : const Color(0xFF865D36),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 10,
                  ),
                ),
                onPressed: (_isFormValid && !_isSubmitting)
                    ? _performStockAdjustment
                    : null,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        _lifecycleState ==
                                StockAdjustmentLifecycleState.outcomeUncertain
                            ? 'Retry / Check Status'
                            : 'Confirm Adjustment',
                      ),
              ),
            ],
          ),
      ],
    );
  }

  // 4. Right-side Summary Card
  Widget _buildSummaryCard() {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    final hasValidInputs = _isFormValid;
    final delta = _delta;

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Adjustment Summary',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                if (hasValidInputs)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Ready',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF865D36),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Contextual display: before complete input vs after valid input
            if (!hasValidInputs) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE9E0D3)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.tune_rounded,
                      size: 18,
                      color: Color(0xFF865D36),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Select a variant and enter adjustment details.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              _buildSummaryRow('Product', _selectedProduct?.name ?? '—'),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'Variant',
                _formatVariantTitle(_selectedVariant),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow('SKU', _selectedVariant?.sku ?? '—'),
              const SizedBox(height: 8),
              _buildSummaryRow('Location', _selectedLocation?.name ?? '—'),
              const Divider(height: 18, color: Color(0xFFE5E7EB)),
              _buildSummaryRow('Current', '$_currentStock units'),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'Stock Change',
                '${delta >= 0 ? '+' : ''}$delta units',
                color: delta < 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF16A34A),
                bold: true,
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'New Available Stock',
                '$_expectedStock units',
                color: const Color(0xFF865D36),
                bold: true,
              ),
              if (_selectedReason != null) ...[
                const SizedBox(height: 8),
                _buildSummaryRow('Reason', _selectedReason!),
              ],
            ],

            const SizedBox(height: 20),

            // CTA Button
            SizedBox(
              width: double.infinity,
              child: (!canAdjust)
                  ? ThreadStockTooltip.disabled(
                      title: 'Adjust Stock',
                      reason:
                          'You need inventory.adjust permission to modify stock levels.',
                      child: ElevatedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.lock_outline_rounded, size: 18),
                        label: Text(
                          _currentStep < 3
                              ? 'Review Adjustment'
                              : 'Confirm & Adjust Stock',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      ),
                    )
                  : (!hasValidInputs && _currentStep == 3)
                  ? ThreadStockTooltip.disabled(
                      title: 'Confirm Adjustment',
                      reason:
                          'Complete all required adjustment fields before confirming.',
                      child: ElevatedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          'Confirm & Adjust Stock',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed:
                          (!canAdjust || !hasValidInputs || _isSubmitting)
                          ? null
                          : () {
                              if (_currentStep == 1) {
                                _updateState(() => _currentStep = 2);
                              } else if (_currentStep == 2) {
                                _updateState(() => _currentStep = 3);
                              } else {
                                _performStockAdjustment();
                              }
                            },
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        _isSubmitting
                            ? 'Adjusting Stock...'
                            : _currentStep < 3
                            ? 'Review Adjustment'
                            : 'Confirm & Adjust Stock',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 0,
                      ),
                    ),
            ),
            if (!canAdjust) ...[
              const SizedBox(height: 8),
              Text(
                'Requires inventory.adjust permission',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: const Color(0xFF9CA3AF),
                ),
                textAlign: TextAlign.center,
              ),
            ] else if (!hasValidInputs) ...[
              const SizedBox(height: 8),
              Text(
                'Complete all required fields to continue',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: const Color(0xFF9CA3AF),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // 5. Simplified Audit Trail Note
  Widget _buildAuditNote() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF4EB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9E0D3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded, color: Color(0xFF865D36), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Every stock adjustment is recorded in Stock History.',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF634832),
              ),
            ),
          ),
          if (widget.onViewHistory != null)
            TextButton(
              onPressed: widget.onViewHistory,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF865D36),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'View Stock History',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
