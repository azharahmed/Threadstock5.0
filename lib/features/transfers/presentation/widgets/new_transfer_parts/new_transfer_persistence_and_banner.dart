// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../new_stock_transfer_view.dart';

extension _NewTransferPersistenceAndBanner on NewStockTransferViewState {
  void _handleBusinessContextChanged() {
    _contextGeneration++;
    _onPickerContextInvalidated?.call();
    if (!mounted) return;
    _updateState(() {
      _items.clear();
      _fromLocation = '';
      _toLocation = '';
      _isLoadingLocations = true;
      _checkUnresolvedOperation();
    });
    _loadLocations();
  }

  List<String> get _toLocationOptions {
    final active = _activeLocations;
    return active
        .map((l) => l.name)
        .where((name) => name != _fromLocation)
        .toList();
  }

  Future<void> _loadLocations({String? newlyCreatedName}) async {
    final gen = ++_locationLoadGen;
    final startBiz = CurrentBusinessService.instance.currentBusinessId;
    try {
      final locs = await _locationRepository.getLocations();
      if (!mounted || gen != _locationLoadGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      _updateState(() {
        _locations = locs;
        final active = _activeLocations;
        final activeNames = active.map((l) => l.name).toSet();

        // 1. Preserve existing valid source location if present in active locations
        if (_fromLocation.isEmpty || !activeNames.contains(_fromLocation)) {
          final newFrom = active.isNotEmpty ? active.first.name : '';
          if (newFrom != _fromLocation) {
            _fromLocation = newFrom;
            _contextGeneration++;
            _onPickerContextInvalidated?.call();
          }
        }

        // 2. Determine valid destination options (active and != _fromLocation)
        final validDestinations = active
            .where((l) => l.name != _fromLocation)
            .map((l) => l.name)
            .toList();

        // 3. To Location: if newlyCreatedName is valid, select it!
        if (newlyCreatedName != null && validDestinations.contains(newlyCreatedName)) {
          _toLocation = newlyCreatedName;
        } else if (_toLocation.isNotEmpty && validDestinations.contains(_toLocation)) {
          // Keep existing valid destination
        } else if (validDestinations.isNotEmpty) {
          _toLocation = validDestinations.first;
        } else {
          _toLocation = '';
        }

        _isLoadingLocations = false;
      });
    } catch (e) {
      if (!mounted || gen != _locationLoadGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      _updateState(() => _isLoadingLocations = false);
    }
  }

  Future<void> _showAddLocationDialog() async {
    final createdName = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SizedBox(
          width: 720,
          height: 640,
          child: AddLocationView(
            onCancel: () => Navigator.of(ctx).pop(null),
            onCreated: (newLocationName) => Navigator.of(ctx).pop(newLocationName),
          ),
        ),
      ),
    );
    if (createdName != null && mounted) {
      await _loadLocations(newlyCreatedName: createdName);
    }
  }

  void _onFromLocationSelected(String newFrom) {
    if (newFrom == _fromLocation) return;
    _contextGeneration++;
    _onPickerContextInvalidated?.call();
    _updateState(() {
      _fromLocation = newFrom;
      final validTo = _toLocationOptions;
      if (!validTo.contains(_toLocation)) {
        _toLocation = validTo.isNotEmpty ? validTo.first : '';
      }
    });
    _onFromLocationChanged(newFrom);
  }

  Future<void> _onFromLocationChanged(String newLocName) async {
    if (_items.isEmpty) return;
    final loc = _locations.where((l) => l.name == newLocName).firstOrNull;
    if (loc == null) return;
    final startBiz = CurrentBusinessService.instance.currentBusinessId;
    final gen = ++_revalidateStockGen;
    final bizId = loc.businessId.isNotEmpty
        ? loc.businessId
        : (await _transfersRepo.resolveCurrentBusinessId() ??
            CurrentBusinessService.instance.currentBusinessId);
    if (!mounted || gen != _revalidateStockGen) return;
    if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
    if (bizId == null) return;
    if (!TransfersRepository.canonicalUuidRegex.hasMatch(loc.id) ||
        !TransfersRepository.canonicalUuidRegex.hasMatch(bizId)) {
      return;
    }

    try {
      final variants = await _transfersRepo
          .getTransferPickableVariants(
            businessId: bizId,
            sourceLocationId: loc.id,
          );
      if (!mounted || gen != _revalidateStockGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      final variantStockMap = {
        for (final v in variants) v.variantId: v.availableAtSource,
      };

      _updateState(() {
        for (final item in _items) {
          if (item.variantId != null) {
            item.srcAvailable = variantStockMap[item.variantId] ?? 0;
          }
        }
      });

      final attentionCount = _attentionItemsCount;
      if (attentionCount > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$attentionCount transfer item${attentionCount > 1 ? "s need" : " needs"} attention after changing the source location.',
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      AppLogger.warn('NewStockTransferView', 'revalidation error: $e');
    }
  }

  void _checkUnresolvedOperation() {
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final uid = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId ?? '';
    if (bizId.isNotEmpty && uid.isNotEmpty) {
      _unresolvedOp = PendingTransferOperationStore.instance.getUnresolvedCreate(
        businessId: bizId,
        userId: uid,
      );
    } else {
      _unresolvedOp = null;
    }
  }

  Future<void> _reconcileUnresolvedOperation() async {
    final op = _unresolvedOp;
    if (op == null) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final uid = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId ?? '';
    if (bizId.isEmpty || uid.isEmpty) return;

    _updateState(() {
      _isReconciling = true;
      _reconciliationMessage = null;
    });

    try {
      // Conservative Reconciliation:
      // The backend RPC create_stock_transfer does not accept or store an idempotency request UUID.
      // Therefore, client-side heuristic matching on source/destination/notes CANNOT confirm invocation.
      // Retain unresolved intent until deterministic evidence exists.
      await _transfersRepo.getTransfers(businessId: bizId);
      if (!mounted) return;

      _updateState(() {
        _isReconciling = false;
        _reconciliationMessage =
            'Transfer create outcome remains uncertain. Because create_stock_transfer does not support an idempotency request UUID, existing transfers cannot prove this invocation committed without deterministic evidence. Form input is preserved; resubmission remains blocked to protect inventory invariants.';
      });
    } catch (e) {
      if (!mounted) return;
      _updateState(() {
        _isReconciling = false;
        _reconciliationMessage =
            'Reconciliation query failed: ${e.toString().replaceAll('Exception: ', '')}. Retaining uncertainty.';
      });
    }
  }

  Widget _buildUnresolvedBanner() {
    final op = _unresolvedOp;
    if (op == null) return const SizedBox.shrink();

    final opType = op.operationType == 'create_and_ship' ? 'creation and shipment' : 'creation';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFD97706),
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Transfer creation outcome uncertain',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A previous attempt to execute transfer $opType (Op: ${op.operationId.substring(0, 8)}...) encountered an indeterminate network interruption or timeout. Form input is preserved. Because transfer creation lacks server-side request deduplication, blind resubmission is blocked to protect inventory invariants.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF78350F),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _isReconciling ? null : _reconcileUnresolvedOperation,
                icon: _isReconciling
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF92400E),
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 16, color: Color(0xFF92400E)),
                label: Text(
                  _isReconciling ? 'Checking...' : 'Verify Status',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF92400E),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFFDE68A)),
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
          if (_reconciliationMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                _reconciliationMessage!,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _handleSaveTransfer({required bool isShip}) async {
    if (_isSaving || _unresolvedOp != null) return;
    if (!AuthorizationService.instance.can('transfers.manage')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unauthorized: transfer management permission required.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_activeLocations.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'At least 2 active locations required to transfer stock.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final fromLoc = _locations
        .where((l) => l.name == _fromLocation)
        .firstOrNull;
    final toLoc = _locations.where((l) => l.name == _toLocation).firstOrNull;

    if (fromLoc == null || toLoc == null || fromLoc.id == toLoc.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Source and destination locations must be different.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one item to the transfer manifest.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_attentionItemsCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$_attentionItemsCount transfer item${_attentionItemsCount > 1 ? "s" : ""} exceed available stock at source. Please adjust quantities.',
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Synchronously acquire busy guard BEFORE first await to eliminate race conditions
    _updateState(() => _isSaving = true);
    final startBizId = CurrentBusinessService.instance.currentBusinessId;

    String? inFlightOpId;

    try {
      final bizId = await _transfersRepo.resolveCurrentBusinessId();
      final userId = AuthService.instance.currentUser?.id ?? (await _transfersRepo.resolveCurrentUserId());
      if (!mounted) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBizId) {
        return;
      }
      if (bizId == null || bizId.isEmpty || userId == null || userId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Missing active business or actor context. Transfer creation cancelled.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (!AuthorizationService.instance.can('transfers.manage')) {
        throw StateError('Unauthorized: transfer management permission required.');
      }

      _checkUnresolvedOperation();
      if (_unresolvedOp != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Cannot create transfer: An unresolved create operation already exists for this business. Resubmission blocked until reconciliation.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final lines = _items.map((it) {
        return {
          'product_name': it.name,
          'sku': it.sku,
          'quantity': it.transferQty,
          if (it.variantId != null) 'variant_id': it.variantId,
        };
      }).toList();

      final opId = PendingTransferOperationStore.generateOperationId();
      inFlightOpId = opId;
      try {
        await PendingTransferOperationStore.instance.recordInFlight(
          operationId: opId,
          businessId: bizId,
          userId: userId,
          transferId: 'pending_create_$opId',
          operationType: isShip ? 'create_and_ship' : 'create',
          sourceLocationId: fromLoc.id,
          destinationLocationId: toLoc.id,
          payload: {
            'is_ship': isShip,
            'notes': _notesController.text.trim(),
            'lines': lines,
          },
          baseline: {
            'items_count': _items.length,
          },
        );
      } catch (e) {
        // FAIL CLOSED: Zero dispatch calls if persistence fails
        _checkUnresolvedOperation();
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Cannot create transfer: Failed to persist durable operation safely ($e).'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      // Recheck context and permissions after journal await before RPC dispatch
      final postJournalBizId = CurrentBusinessService.instance.currentBusinessId;
      final postJournalUserId = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId;
      if (postJournalBizId != startBizId ||
          postJournalUserId != userId ||
          !AuthorizationService.instance.can('transfers.manage')) {
        return;
      }

      final res = await _transfersRepo.createTransfer(
        businessId: bizId,
        sourceLocationId: fromLoc.id,
        destinationLocationId: toLoc.id,
        status: isShip ? 'in_transit' : 'draft',
        notes: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : null,
        lines: lines,
      );

      await PendingTransferOperationStore.instance.markConfirmed(opId);
      _unresolvedOp = null;

      if (!mounted) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBizId) {
        return;
      }

      if (res['id'] != null || res['status'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isShip
                  ? 'Stock transfer shipped successfully.'
                  : 'Transfer draft saved successfully.',
            ),
            backgroundColor: const Color(0xFF181513),
            behavior: SnackBarBehavior.floating,
          ),
        );
        if (isShip) {
          widget.onShipTransfer?.call();
        } else {
          widget.onSaveDraft?.call();
        }
      }
    } catch (e) {
      if (inFlightOpId != null) {
        final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
        if (isRejection) {
          await PendingTransferOperationStore.instance.markDefinitelyRejected(
            inFlightOpId,
            errorDetails: e.toString(),
          );
          _unresolvedOp = null;
          if (mounted) {
            final errText = e.toString().replaceAll('Exception: ', '');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Transfer creation rejected: $errText'),
                backgroundColor: const Color(0xFFDC2626),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        } else {
          await PendingTransferOperationStore.instance.markOutcomeUncertain(
            inFlightOpId,
            errorDetails: e.toString(),
          );
          _checkUnresolvedOperation();
          if (mounted) {
            final isConfirmationFailure = e.toString().contains('Authoritative confirmation failed') ||
                e.toString().contains('malformed') ||
                e.toString().contains('contradictory');
            final messageText = isConfirmationFailure
                ? 'Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain. Form input is preserved; blind resubmission is blocked to prevent duplicate orders.'
                : 'Transfer creation outcome could not be confirmed. Outcome is uncertain. Form input is preserved; blind resubmission is blocked to prevent duplicate orders.';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(messageText),
                backgroundColor: const Color(0xFFD97706),
                duration: const Duration(seconds: 6),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      } else {
        if (mounted) {
          final errText = e.toString().replaceAll('Exception: ', '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: $errText'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } finally {
      if (mounted) _updateState(() => _isSaving = false);
    }
  }
}
