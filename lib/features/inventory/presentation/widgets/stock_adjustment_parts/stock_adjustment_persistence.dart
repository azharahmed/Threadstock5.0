// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../stock_adjustment_view.dart';

extension _StockAdjustmentPersistence on StockAdjustmentViewState {
  Future<void> _initializeData() async {
    _updateState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      var locs = await _locationRepo.getLocations();
      final prods = await _productRepo.getProducts();

      if (locs.isEmpty && widget.initialProductId != null) {
        try {
          final p = await _productRepo.getProduct(widget.initialProductId!);
          if (p != null) {
            locs = await _locationRepo.getLocations(businessId: p.businessId);
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('StockAdjustmentView', 'Handled exception in _initializeData', error, stackTrace);
        }
      }

      _locations = locs;
      _products = prods.where((p) => p.status == 'active').toList();

      // Authoritative location resolution:
      // Stock adjustment is ALWAYS scoped to one concrete location.
      // 1. If caller provided a valid initialLocationId, use it.
      // 2. If caller provided a valid initialLocation name, use it.
      // 3. Otherwise use the application's current operational location (CurrentBusinessService).
      // 4. Fallback to the first location in _locations.
      // 'all', 'All Locations', and 'none' are NEVER valid adjustment locations.
      if (_locations.isNotEmpty) {
        StockLocation? matchedLoc;
        if (widget.initialLocationId != null &&
            widget.initialLocationId!.isNotEmpty &&
            widget.initialLocationId != 'all' &&
            widget.initialLocationId != 'All Locations' &&
            widget.initialLocationId != 'none') {
          matchedLoc = _locations
              .where((l) => l.id == widget.initialLocationId)
              .firstOrNull;
        }

        if (matchedLoc == null &&
            widget.initialLocation.isNotEmpty &&
            widget.initialLocation != 'all' &&
            widget.initialLocation != 'All Locations' &&
            widget.initialLocation != 'none') {
          matchedLoc = _locations
              .where((l) => l.name == widget.initialLocation)
              .firstOrNull;
        }

        if (matchedLoc == null) {
          final curLoc = CurrentBusinessService.instance.currentLocationId;
          final curInvLoc =
              CurrentBusinessService.instance.currentInventoryLocationId;
          final activeAppLocId =
              (curLoc != null && curLoc != 'all' && curLoc != 'none')
                  ? curLoc
                  : ((curInvLoc != 'all' && curInvLoc != 'none')
                      ? curInvLoc
                      : null);

          if (activeAppLocId != null) {
            matchedLoc =
                _locations.where((l) => l.id == activeAppLocId).firstOrNull;
          }
        }

        _selectedLocation = matchedLoc ?? _locations.first;
      } else {
        _selectedLocation = null;
      }

      // Load inventory summaries strictly scoped to the authoritative adjustment location
      try {
        _summaries = await _inventoryRepo.getProductInventorySummaries(
          locationId: _selectedLocation?.id,
        );
      } catch (e) {
        _balanceFetchError = 'Unable to load stock';
      }

      // Handle product preselection
      if (widget.initialProductId != null) {
        Product? prod;
        try {
          prod = await _productRepo.getProduct(widget.initialProductId!);
        } catch (error, stackTrace) {
          AppLogger.swallowed('StockAdjustmentView', 'Handled exception in operation', error, stackTrace);
        }

        if (prod != null) {
          if (!_products.any((p) => p.id == prod!.id)) {
            _products.insert(0, prod);
          }
          _selectedProduct = prod;
        } else if (_products.isNotEmpty) {
          _selectedProduct = _products.firstWhere(
            (p) => p.id == widget.initialProductId,
            orElse: () => _products.first,
          );
        }
      } else if (_products.isNotEmpty) {
        _selectedProduct = _products.first;
      }

      if (_selectedProduct != null) {
        await _loadVariantsForProduct(
          _selectedProduct!.id,
          targetVariantId: widget.initialVariantId,
        );
      }

      await _refreshBalance();

      if (mounted) {
        _updateState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        _updateState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _performStockAdjustment() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      _updateState(() {
        _errorMessage =
            'Permission denied: You do not have inventory.adjust permission.';
      });
      return;
    }

    if (!_isFormValid) {
      _updateState(() {
        _errorMessage =
            'Please complete all required fields before confirming.';
      });
      return;
    }

    final currentBizId = CurrentBusinessService.instance.currentBusinessId;
    final bId = currentBizId ?? 'default';
    final uId = AuthService.instance.currentUser?.id ?? 'local_user';
    final locId = _selectedLocation!.id;
    final varId = _selectedVariant!.id;
    final delta = _delta;
    final previousStock = _currentStock;
    final variantTitle = _formatVariantTitle(_selectedVariant);
    final reason = _selectedReason!;
    final notes = _notesController.text.trim().isNotEmpty
        ? _notesController.text.trim()
        : null;
    final ref = _refController.text.trim().isNotEmpty
        ? _refController.text.trim()
        : null;
    final adjType = _adjustmentType.name;

    // Check if there is an exact matching unresolved operation in durable store
    final pendingOp = PendingStockOperationStore.instance.findMatchingExactIntent(
      businessId: bId,
      userId: uId,
      locationId: locId,
      variantId: varId,
      delta: delta,
      reason: reason,
      referenceId: ref,
      notes: notes,
      adjustmentType: adjType,
    );

    if (pendingOp != null) {
      // Re-use the pending operation's UUID so PostgreSQL recognizes it idempotently!
      _activeOperationId = pendingOp.operationId;
    } else {
      _activeOperationId ??= StockAdjustmentViewState._generateOperationId();
    }
    final operationId = _activeOperationId!;
    final dispatchedOpId = operationId;
    final dispatchedBusinessId = currentBizId;
    final dispatchedUserId = uId;
    final requestGeneration = ++_submissionGeneration;

    // 1. PERSIST IN-FLIGHT RECORD TO DURABLE STORE BEFORE DISPATCH (Check 1 requirement 1)
    try {
      await PendingStockOperationStore.instance.recordInFlight(
        PendingStockOperation(
          operationId: dispatchedOpId,
          businessId: bId,
          userId: dispatchedUserId,
          locationId: locId,
          variantId: varId,
          sku: _selectedVariant?.sku,
          productName: _selectedProduct?.name,
          variantTitle: variantTitle,
          quantityDelta: delta,
          expectedCurrentQty: previousStock,
          reason: reason,
          adjustmentType: adjType,
          referenceId: ref,
          notes: notes,
          dispatchedAt: DateTime.now(),
          status: 'in_flight',
        ),
      );
    } catch (e) {
      if (mounted) {
        _updateState(() {
          _isSubmitting = false;
          _lifecycleState = StockAdjustmentLifecycleState.notSubmitted;
          _errorMessage =
              'Pre-dispatch persistence failure: Unable to record operation to local durable storage ($e). Adjustment aborted for safety.';
        });
      }
      return;
    }

    _updateState(() {
      _isSubmitting = true;
      _lifecycleState = StockAdjustmentLifecycleState.submitting;
      _errorMessage = null;
    });

    try {
      final res = await _inventoryRepo.adjustStock(
        locationId: locId,
        variantId: varId,
        quantityDelta: delta,
        expectedCurrentQty: previousStock,
        reason: reason,
        notes: notes,
        referenceId: ref,
        idempotencyKey: operationId,
      );

      final isReplay = res['idempotent_replay'] == true;
      final currentLiveStock = res['current_available_qty'] ??
          res['balance_after'] ??
          _expectedStock;
      final operationPostedStock =
          res['operation_posted_qty'] ?? res['new_qty'] ?? currentLiveStock;
      final operationPrevStock = res['operation_previous_qty'] ??
          res['previous_qty'] ??
          previousStock;

      // 2. ALWAYS MARK RESOLVED IN DURABLE STORE FIRST (Survives navigation, disposal, and app restart)
      await PendingStockOperationStore.instance.markResolved(
        dispatchedOpId,
        isReplay: isReplay,
        details:
            'Delta: $delta, Stock: $operationPrevStock → $operationPostedStock (Live: $currentLiveStock)',
      );

      // 3. HARDENED ASYNC GENERATION & CONTEXT GUARD (Check 4)
      if (!mounted) return;
      if (_submissionGeneration != requestGeneration) return;
      if (_activeOperationId != dispatchedOpId) return;
      if (CurrentBusinessService.instance.currentBusinessId !=
          dispatchedBusinessId) {
        return;
      }
      if ((AuthService.instance.currentUser?.id ?? 'local_user') !=
          dispatchedUserId) {
        return;
      }

      _updateState(() {
        _lifecycleState = isReplay
            ? StockAdjustmentLifecycleState.confirmedPreviouslyPosted
            : StockAdjustmentLifecycleState.confirmedPosted;
        _currentStock = currentLiveStock;
        _variantStockMap[_selectedVariant!.id] = currentLiveStock;
        _successData = {
          'variant': variantTitle,
          'sku': _selectedVariant?.sku ?? '',
          'from': operationPrevStock,
          'to': operationPostedStock,
          'currentLive': currentLiveStock,
          'delta': delta,
          'isReplay': isReplay,
          'operationId': operationId,
        };
        // Reset activeOperationId on confirmed completion so next operation is fresh
        _activeOperationId = null;
      });

      // Trigger immediate live updates across the application
      widget.onAdjustStockCompleted?.call();

      final String message;
      if (isReplay) {
        if (currentLiveStock != operationPostedStock) {
          message =
              'Operation was previously posted ($operationPrevStock → $operationPostedStock units). Current stock has since moved to $currentLiveStock units.';
        } else {
          message =
              'Operation was previously posted (Idempotent replay: $operationPostedStock units).';
        }
      } else {
        message =
            'Stock updated successfully: $variantTitle ($previousStock → $currentLiveStock units)';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isReplay
                    ? Icons.info_outline_rounded
                    : Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor:
              isReplay ? const Color(0xFF1E40AF) : const Color(0xFF16A34A),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      );
    } catch (e) {
      final str = e.toString().toLowerCase();
      final isTimeout = str.contains('timeout') ||
          str.contains('504') ||
          str.contains('network') ||
          str.contains('socket') ||
          str.contains('connection');

      if (isTimeout) {
        // Mark as outcome_uncertain in durable store on disk
        await PendingStockOperationStore.instance.markUncertain(
          dispatchedOpId,
          error: e.toString(),
        );
      } else {
        // Mark as definitely_rejected in durable store on disk
        await PendingStockOperationStore.instance.markRejected(
          dispatchedOpId,
          error: e.toString(),
        );
      }

      // Hardened UI guard (Check 4)
      if (mounted &&
          _submissionGeneration == requestGeneration &&
          _activeOperationId == dispatchedOpId &&
          CurrentBusinessService.instance.currentBusinessId ==
              dispatchedBusinessId &&
          (AuthService.instance.currentUser?.id ?? 'local_user') ==
              dispatchedUserId) {
        _updateState(() {
          if (isTimeout) {
            _lifecycleState = StockAdjustmentLifecycleState.outcomeUncertain;
            _errorMessage =
                'Connection timed out while processing adjustment. The outcome is uncertain. You can safely retry with the same operation identity.';
          } else {
            _lifecycleState = StockAdjustmentLifecycleState.confirmedRejected;
            _errorMessage = _formatErrorMessage(e);
            _activeOperationId = null;
          }
        });
      }
    } finally {
      if (mounted && _submissionGeneration == requestGeneration) {
        _updateState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _confirmAbandonUnresolvedOperation({
    required VoidCallback onConfirmed,
  }) async {
    final opId = _activeOperationId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
            const SizedBox(width: 10),
            Text(
              'Unresolved Stock Operation',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: Text(
          'A stock adjustment was previously dispatched (ID: ${opId != null && opId.length >= 8 ? opId.substring(0, 8) : opId}...), but server confirmation timed out. '
          'ThreadStock securely preserves this operation in durable local storage so that retrying or resubmitting will check its status and prevent duplicate stock movements.\n\n'
          'Are you sure you want to leave or reset this view?',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Keep Operation',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Abandon Operation'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      if (opId != null) {
        await PendingStockOperationStore.instance.markUncertain(opId);
      }
      _updateState(() {
        _activeOperationId = null;
        _lifecycleState = StockAdjustmentLifecycleState.notSubmitted;
        _errorMessage = null;
      });
      onConfirmed();
    }
  }

  Widget _buildPendingUnresolvedBanner() {
    final pending = currentPendingUnresolved;
    if (pending == null) return const SizedBox.shrink();

    final deltaStr = pending.quantityDelta > 0
        ? '+${pending.quantityDelta}'
        : '${pending.quantityDelta}';
    final idShort = pending.operationId.length >= 8
        ? pending.operationId.substring(0, 8)
        : pending.operationId;

    return Container(
      key: const ValueKey('pending_unresolved_banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Color(0xFFD97706), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Unresolved Operation Pending ($idShort... for $deltaStr units). Server outcome uncertain.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'This stock movement may already have posted. ThreadStock securely preserves this operation identity to prevent duplicate adjustments.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            key: const ValueKey('resolve_pending_operation_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () {
              _updateState(() {
                _quantity = pending.quantityDelta.abs();
                _quantityController.text = _quantity.toString();
                _selectedReason = pending.reason;
                _notesController.text = pending.notes ?? '';
                _refController.text = pending.referenceId ?? '';
                _activeOperationId = pending.operationId;
                _currentStep = 3;
                _lifecycleState = StockAdjustmentLifecycleState.outcomeUncertain;
              });
            },
            child: const Text('Resolve Pending Operation'),
          ),
        ],
      ),
    );
  }
}
