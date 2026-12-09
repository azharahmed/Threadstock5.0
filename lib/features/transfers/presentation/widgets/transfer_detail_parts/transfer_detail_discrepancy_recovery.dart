// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../transfer_order_detail_view.dart';

extension _TransferDetailDiscrepancyRecovery on _TransferOrderDetailViewState {
  String get _discrepancyDisabledReason {
    if (_isLoadingDetails) {
      return 'Verifying authoritative transfer details and location eligibility...';
    }
    if (_detailsRecordMissing) {
      return 'Transfer details missing or inaccessible in current tenant.';
    }
    if (_detailsErrorMessage != null) {
      return 'Error loading transfer details: $_detailsErrorMessage';
    }
    if (!AuthorizationService.instance.can('transfers.manage')) {
      return 'Action unavailable: requires transfers.manage permission.';
    }
    if (_unresolvedOp != null || _hasForeignLock) {
      return 'Action locked: pending transfer operation in progress.';
    }
    final srcLoc = _sourceLocationId;
    final dstLoc = _destinationLocationId;
    if ((srcLoc == null || srcLoc.trim().isEmpty) &&
        (dstLoc == null || dstLoc.trim().isEmpty)) {
      return 'Action unavailable: transfer order has no valid source or destination location.';
    }
    final hasLoc = _hasLocationAccess(srcLoc) || _hasLocationAccess(dstLoc);
    if (!hasLoc) {
      return 'Action unavailable: your role is not assigned to the source or destination location.';
    }
    return '';
  }

  String get _recoveryDisabledReason {
    if (_isLoadingDetails) {
      return 'Verifying authoritative transfer details and location eligibility...';
    }
    if (_detailsRecordMissing) {
      return 'Transfer details missing or inaccessible in current tenant.';
    }
    if (_detailsErrorMessage != null) {
      return 'Error loading transfer details: $_detailsErrorMessage';
    }
    if (!AuthorizationService.instance.can('transfers.manage')) {
      return 'Recovery unavailable: requires transfers.manage permission.';
    }
    if (_hasForeignLock) {
      return 'Recovery locked: pending transfer operation in progress.';
    }
    final dstLoc = _destinationLocationId;
    if (dstLoc == null || dstLoc.trim().isEmpty) {
      return 'Recovery unavailable: transfer order has no valid destination location.';
    }
    if (!_hasLocationAccess(dstLoc)) {
      return 'Recovery unavailable: your role is not assigned to the destination location.';
    }
    return '';
  }

  bool get _canResolveDiscrepancy {
    if (_isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null) {
      return false;
    }
    final canManage = AuthorizationService.instance.can('transfers.manage') &&
        _unresolvedOp == null &&
        !_hasForeignLock;
    final hasLocAccess = _hasLocationAccess(_sourceLocationId) ||
        _hasLocationAccess(_destinationLocationId);
    return canManage && hasLocAccess;
  }

  bool get _canRecoverStock {
    if (_isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null) {
      return false;
    }
    final canManage = AuthorizationService.instance.can('transfers.manage') &&
        !_hasForeignLock;
    final hasLocAccess = _hasLocationAccess(_destinationLocationId);
    return canManage && hasLocAccess;
  }

  void _checkUnresolvedOperation() {
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final tid = widget.transferId.trim();
    final uid = AuthService.instance.currentUser?.id ?? '';
    if (bizId.isNotEmpty && tid.isNotEmpty && uid.isNotEmpty) {
      _unresolvedOp = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: tid,
        businessId: bizId,
        userId: uid,
      );
      _hasForeignLock = PendingTransferOperationStore.instance.hasForeignUnresolvedLock(
        transferId: tid,
        businessId: bizId,
        userId: uid,
      );
    } else {
      _unresolvedOp = null;
      _hasForeignLock = false;
    }
  }

  Future<void> _reconcileUnresolvedOperation() async {
    final op = _unresolvedOp;
    if (op == null) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final targetId = widget.transferId.trim();
    final uid = AuthService.instance.currentUser?.id ?? '';
    final locGen = CurrentBusinessService.instance.locationGeneration;
    final ctxGen = _contextGeneration;
    if (bizId.isEmpty || targetId.isEmpty || uid.isEmpty) return;

    _updateState(() {
      _isReconciling = true;
      _reconciliationMessage = null;
    });

    try {
      final details = await _transfersRepo.getTransferDetails(
        transferId: targetId,
        businessId: bizId,
      );

      if (!mounted ||
          CurrentBusinessService.instance.currentBusinessId != bizId ||
          AuthService.instance.currentUser?.id != uid ||
          CurrentBusinessService.instance.locationGeneration != locGen ||
          _contextGeneration != ctxGen ||
          widget.transferId.trim() != targetId) {
        return;
      }

      if (details == null) {
        _updateState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Reconciliation check: Transfer record not found or inaccessible.';
        });
        return;
      }

      final serverStatus = details['status']?.toString().toLowerCase() ?? '';
      bool confirmed = false;

      if (op.operationType == 'cancel') {
        if (serverStatus == 'cancelled') {
          confirmed = true;
        }
      } else if (op.operationType == 'ship') {
        if (serverStatus == 'in_transit' ||
            serverStatus == 'received' ||
            serverStatus == 'completed') {
          confirmed = true;
        }
      } else if (op.operationType == 'receive') {
        final payloadLines = (op.payload['lines'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final rawLines = details['lines'] as List? ?? [];
        bool allMatch = payloadLines.isNotEmpty;
        for (final pl in payloadLines) {
          final targetLineId = pl['line_id']?.toString();
          final targetQty = pl['received_quantity'] as int?;
          if (targetLineId == null || targetQty == null) continue;

          final matchedServerLine = rawLines
              .where((sl) => (sl as Map)['id']?.toString() == targetLineId)
              .firstOrNull;

          if (matchedServerLine == null) {
            allMatch = false;
            break;
          }

          final sReceived =
              (matchedServerLine as Map)['received_quantity'] as int? ?? 0;
          if (sReceived < targetQty) {
            allMatch = false;
            break;
          }
        }

        if (allMatch) {
          confirmed = true;
        }
      } else if (op.operationType == 'receive_all') {
        if (serverStatus == 'received' || serverStatus == 'completed') {
          final rawLines = details['lines'] as List? ?? [];
          bool allLinesReceived = rawLines.isNotEmpty;
          for (final l in rawLines) {
            final map = Map<String, dynamic>.from(l as Map);
            final expected = (map['quantity'] as num?)?.toInt() ?? 0;
            final rec = (map['received_quantity'] as num?)?.toInt() ?? 0;
            if (rec < expected) {
              allLinesReceived = false;
              break;
            }
          }
          if (allLinesReceived) {
            confirmed = true;
          }
        }
      } else if (op.operationType == 'recovery') {
        final expectedReqId = op.recoveryRequestId ?? op.operationId;
        final expectedLineId = op.lineId ?? op.payload['line_id']?.toString();
        final expectedQty = (op.payload['quantity'] as num?)?.toInt();

        // Missing expected identity or quantity must fail closed, never become a wildcard.
        if (expectedReqId.isEmpty ||
            expectedLineId == null ||
            expectedLineId.isEmpty ||
            expectedQty == null ||
            expectedQty <= 0) {
          confirmed = false;
        } else {
          final recoveries = await _transfersRepo.getTransferRecoveries(
            transferId: targetId,
            requestId: expectedReqId,
            businessId: bizId,
          );

          if (!mounted ||
              CurrentBusinessService.instance.currentBusinessId != bizId ||
              AuthService.instance.currentUser?.id != uid ||
              CurrentBusinessService.instance.locationGeneration != locGen ||
              _contextGeneration != ctxGen ||
              widget.transferId.trim() != targetId) {
            return;
          }

          if (recoveries.isNotEmpty) {
            final matched = recoveries.any((rec) {
              final recReqId = rec['request_id']?.toString();
              final recBizId = rec['business_id']?.toString();
              final recTrfId = rec['transfer_id']?.toString();
              final recLineId = rec['line_id']?.toString();
              final recQty = (rec['quantity'] as num?)?.toInt();

              return recReqId == expectedReqId &&
                  recBizId == bizId &&
                  recTrfId == targetId &&
                  recLineId == expectedLineId &&
                  recQty == expectedQty;
            });
            if (matched) {
              confirmed = true;
            }
          }
        }
      } else if (op.operationType == 'resolve_discrepancy') {
        // Authoritative read discrepancy resolution reconciliation
        final isResolved = details['discrepancy_resolved'] == true;
        final serverNotes = details['discrepancy_resolution_notes']?.toString();
        final serverResolvedBy = details['discrepancy_resolved_by']?.toString();
        final expectedNotes = op.payload['resolutionNotes']?.toString();
        final expectedActor = op.userId;

        // Old, missing, inaccessible, or conflicting evidence must retain uncertainty.
        // Missing discrepancy_resolved_by must strictly retain uncertainty.
        if (isResolved &&
            expectedNotes != null &&
            serverNotes == expectedNotes &&
            expectedActor.isNotEmpty &&
            serverResolvedBy != null &&
            serverResolvedBy.isNotEmpty &&
            serverResolvedBy == expectedActor) {
          confirmed = true;
        }
      }

      if (confirmed) {
        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }

        await PendingTransferOperationStore.instance.markConfirmed(
          op.operationId,
        );

        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }

        _updateState(() {
          _isReconciling = false;
          _unresolvedOp = null;
          _reconciliationMessage = null;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Operation ${op.operationId.substring(0, 8)}... reconciled successfully as confirmed.',
              ),
              backgroundColor: const Color(0xFF16A34A),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }
        _updateState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Authoritative read shows transfer is in $serverStatus status or recovery line/quantity does not match. Uncertainty retained. You may re-check outcome or consult server logs.';
        });
      }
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
    if (_hasForeignLock && _unresolvedOp == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF59E0B)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              color: Color(0xFFB45309),
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Resource Locked by Concurrent Session',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Transfer ${widget.transferId} is currently locked by an unresolved operation from another user session. Mutations are locked until that operation is reconciled.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF78350F),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final op = _unresolvedOp;
    if (op == null) return const SizedBox.shrink();

    final isInterrupted = op.status == 'in_flight';
    final statusLabel =
        isInterrupted ? 'In-Flight / Interrupted' : 'Outcome Uncertain';
    final opShort = op.operationId.length >= 8
        ? op.operationId.substring(0, 8)
        : op.operationId;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFB45309),
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Unresolved Transfer Operation ($statusLabel)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A pending ${op.operationType} operation ($opShort...) was sent but completion could not be confirmed. Mutations are locked. Click "Check Outcome" to reconcile with server state.',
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
              ElevatedButton.icon(
                onPressed: _isReconciling ? null : _reconcileUnresolvedOperation,
                icon: _isReconciling
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 16),
                label: const Text('Check Outcome'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFB45309),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (_reconciliationMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.85),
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

  Widget _buildDiscrepancyResolutionCard() {
    final shortageItems = _items.where((i) => i.shortage > 0).toList();
    final totalShortage = shortageItems.fold<int>(0, (sum, i) => sum + i.shortage);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Receiving Discrepancy (Unresolved Shortage)',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total shortage: $totalShortage unit(s) across ${shortageItems.length} manifest line(s).',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                key: const Key('resolve-discrepancy-button'),
                onPressed: _canResolveDiscrepancy && !_isActionInProgress
                    ? _showResolveDiscrepancyDialog
                    : null,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                label: const Text('Resolve Discrepancy'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE2E8F0),
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
          if (!_canResolveDiscrepancy && _discrepancyDisabledReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _discrepancyDisabledReason,
              key: const Key('discrepancy-disabled-reason'),
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF92400E),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if (shortageItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shortage Breakdown:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...shortageItems.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${item.name} (${item.sku})',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF181513),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Shipped: ${item.sentQty} | Received: ${item.receivedQty ?? 0} | Shortage: -${item.shortage}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFFDC2626),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Inventory Effect: Resolving this discrepancy closes the transfer as "Received" and formalizes missing units as transit loss without duplicate stock deductions. The destination keeps already received stock. Any recovered units must later be processed via Audited Stock Recovery.',
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: const Color(0xFF78350F),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditedStockRecoveryCard() {
    final isPendingOrFailed = _isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null;
    final recoverableItems = _items.where((i) => i.shortage > 0).toList();
    final allAccounted = !isPendingOrFailed && recoverableItems.isEmpty;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: allAccounted ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: allAccounted ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: allAccounted ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  allAccounted ? Icons.check_circle_rounded : Icons.inventory_2_outlined,
                  color: allAccounted ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Audited Stock Recovery',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _isLoadingDetails
                          ? 'Verifying authoritative transfer details and location eligibility...'
                          : _detailsRecordMissing
                              ? 'Transfer details missing or inaccessible in current tenant.'
                              : _detailsErrorMessage != null
                                  ? 'Error loading transfer details: $_detailsErrorMessage'
                                  : allAccounted
                                      ? 'All units accounted for. Discrepancy fully closed.'
                                      : 'Discrepancy resolved. Recoverable transit loss: ${recoverableItems.fold<int>(0, (s, i) => s + i.shortage)} unit(s).',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: allAccounted ? const Color(0xFF15803D) : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (!allAccounted)
                ElevatedButton.icon(
                  key: const Key('recover-stock-button'),
                  onPressed: _canRecoverStock && !_isActionInProgress
                      ? _showRecoverStockDialog
                      : null,
                  icon: const Icon(Icons.add_task_rounded, size: 16),
                  label: const Text('Recover Found Stock'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFE2E8F0),
                    disabledForegroundColor: const Color(0xFF94A3B8),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
          if (!allAccounted && !_canRecoverStock && _recoveryDisabledReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _recoveryDisabledReason,
              key: const Key('recovery-disabled-reason'),
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF64748B),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if ((_discrepancyResolutionNotes != null && _discrepancyResolutionNotes!.isNotEmpty) ||
              _discrepancyResolvedBy != null ||
              _discrepancyResolvedAt != null) ...[
            const SizedBox(height: 10),
            Text(
              'Resolution Audit Notes: ${_discrepancyResolutionNotes ?? 'Completed'}'
              '${_discrepancyResolvedBy != null ? ' (by $_discrepancyResolvedBy)' : ''}'
              '${_discrepancyResolvedAt != null ? ' at $_discrepancyResolvedAt' : ''}',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: const Color(0xFF475569),
              ),
            ),
          ],
          if (!allAccounted) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recoverable Lines:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...recoverableItems.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${item.name} (${item.sku})',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF181513),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Sent: ${item.sentQty} | Received: ${item.receivedQty ?? 0} | Recovered: ${item.recoveredQty} | Remaining: ${item.shortage}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF2563EB),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Inventory Effect: Recovered units credit destination inventory with an immutable "transfer_in" ledger transaction.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
