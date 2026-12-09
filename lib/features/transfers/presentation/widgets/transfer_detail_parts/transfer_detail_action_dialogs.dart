// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../transfer_order_detail_view.dart';

extension _TransferDetailActionDialogs on _TransferOrderDetailViewState {
  void _showTrackShipmentModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.local_shipping_outlined,
              color: Color(0xFF2563EB),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Track Shipment',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tracking ID: ${widget.trackingId}',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Carrier: ${widget.carrier} • Status: ${widget.status}',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.circle,
                        size: 10,
                        color: Color(0xFF16A34A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Jan 16, 02:30 PM: Dispatched from Main Warehouse',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.circle,
                        size: 10,
                        color: Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Jan 17, 11:00 AM: In Transit to destination hub',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showReceiveConfirmationDialog() {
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

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate receipt: Active business and authenticated user session required.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Receive Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'Are you sure you want to mark this transfer as received at ${widget.destName}? This will update destination inventory levels.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              _updateState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive_all',
                  payload: {'receive_all': true},
                  baseline: {'status': widget.status},
                );
              } catch (e) {
                if (mounted) {
                  _updateState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot dispatch receipt: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  _updateState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Receipt dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.receiveTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Transfer ${widget.transferId} marked as received.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error receiving transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Receipt outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) _updateState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Confirm Receipt'),
          ),
        ],
      ),
    );
  }

  void _showCancelConfirmationDialog() {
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

    final normStatus = widget.status.trim().toLowerCase();
    final isInTransit = normStatus == 'in_transit' || normStatus == 'in transit';

    if (isInTransit) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text(
            'Cancellation Blocked',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFFDC2626),
            ),
          ),
          content: Text(
            'Cannot cancel an in-transit transfer without a verified physical return workflow. Goods currently in transit cannot be automatically restored to source inventory.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF64748B),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
              ),
              child: const Text('Understood'),
            ),
          ],
        ),
      );
      return;
    }

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate cancellation: Active business and authenticated user session required.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Cancel Draft Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFDC2626),
          ),
        ),
        content: Text(
          'Are you sure you want to cancel this draft transfer order? No inventory has been dispatched.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Keep Active',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              _updateState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'cancel',
                  baseline: {
                    'status': 'draft',
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  _updateState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot cancel transfer: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  _updateState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Cancellation dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.cancelTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Draft transfer ${widget.transferId} was cancelled.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCancelTransfer?.call();
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error cancelling transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Cancellation outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) _updateState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Cancel Transfer'),
          ),
        ],
      ),
    );
  }

  void _showShipConfirmationDialog() {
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

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate shipment: Active business and authenticated user session required.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Ship Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'Are you sure you want to mark this transfer as shipped from ${widget.sourceName}? This will deduct inventory from source available stock.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              _updateState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'ship',
                  baseline: {'status': 'draft'},
                );
              } catch (e) {
                if (mounted) {
                  _updateState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot dispatch shipment: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  _updateState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Shipment dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.shipTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Transfer ${widget.transferId} marked as shipped.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onReceiveTransfer?.call();
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error shipping transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Shipment outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) _updateState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Confirm Shipment'),
          ),
        ],
      ),
    );
  }
}
