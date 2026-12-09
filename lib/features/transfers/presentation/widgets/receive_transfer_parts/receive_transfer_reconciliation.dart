// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../receive_transfer_view.dart';

extension _ReceiveTransferReconciliation on _ReceiveTransferViewState {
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

  Future<void> _loadTransferDetails() async {
    final targetId = widget.transferId.trim();
    if (targetId.isEmpty) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId;
    _loadGeneration++;
    final gen = _loadGeneration;

    _updateState(() {
      _isLoading = true;
      _errorMessage = null;
      _isNotFound = false;
    });

    try {
      final details = await _repo.getTransferDetails(
        transferId: targetId,
        businessId: bizId,
      );

      if (!mounted || _loadGeneration != gen) return;
      if (CurrentBusinessService.instance.currentBusinessId != bizId) return;

      if (details == null) {
        _updateState(() {
          _isLoading = false;
          _isNotFound = true;
          _items = [];
        });
        return;
      }

      final rawLines = details['lines'] as List? ?? [];
      final loadedItems = ReceiveTransferView.mapLinesToReceiveItems(rawLines);

      _updateState(() {
        _isLoading = false;
        _isNotFound = false;
        _currentStatus = details['status']?.toString() ?? widget.status;
        _sourceName = (details['source'] as Map?)?['name']?.toString() ?? widget.sourceName;
        _destName = (details['dest'] as Map?)?['name']?.toString() ?? widget.destName;
        _items = loadedItems;
        _syncControllers();
      });
    } catch (e) {
      if (!mounted || _loadGeneration != gen) return;
      _updateState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '').replaceAll('StateError: ', '');
      });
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
      final details = await _repo.getTransferDetails(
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
      final rawLines = details['lines'] as List? ?? [];

      bool confirmed = false;

      if (op.operationType == 'receive_all') {
        if (serverStatus == 'received' || serverStatus == 'completed') {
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
      } else if (op.operationType == 'receive') {
        final payloadLines = (op.payload['lines'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        // Terminal receipt status alone must NOT confirm an unmatched cumulative receipt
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

        final loadedItems = ReceiveTransferView.mapLinesToReceiveItems(rawLines);
        _updateState(() {
          _isReconciling = false;
          _unresolvedOp = null;
          _reconciliationMessage = null;
          _currentStatus = details['status']?.toString() ?? _currentStatus;
          _items = loadedItems;
          _syncControllers();
        });
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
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
        // Read shows old state or values do not match
        _updateState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Authoritative read shows previous line values. Uncertainty retained to protect against double-crediting. You may re-check outcome or consult server logs.';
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
                    'Transfer ${widget.transferId} is currently locked by an unresolved receipt operation from another user session. Mutations are locked until that operation is reconciled.',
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
                      'Unresolved Receipt Operation ($statusLabel)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A pending receipt ($opShort...) was dispatched but completion could not be confirmed. Mutations are locked to prevent duplicate receipt credit. Click "Check Outcome" to reconcile with server state.',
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
}
