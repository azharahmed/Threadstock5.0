// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../receive_transfer_view.dart';

extension _ReceiveTransferModals on _ReceiveTransferViewState {
  void _showAiSuggestionsModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                border: Border.all(color: const Color(0xFFFDE68A)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'ThreadStock AI Receiving Insights',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFFB45309),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI Auto-Match analyzed purchase order PO-0847 against supplier advance shipping notice.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF78350F),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _buildSuggestionRow(
                icon: Icons.check_circle_outline_rounded,
                iconColor: const Color(0xFF16A34A),
                title: 'Silk Fabric Match: 100%',
                description:
                    '500 Meters of Premium Raw Silk Blend matches Lot #IT-8841 exactly with no dimensional variance.',
              ),
              const SizedBox(height: 12),
              _buildSuggestionRow(
                icon: Icons.warning_amber_rounded,
                iconColor: const Color(0xFFD97706),
                title: 'Worsted Wool Discrepancy: -8 Kgs',
                description:
                    'Expected 350 Kgs, scanned 342 Kgs. Freight carrier noted Box 4 seal damage at customs checkpoint.',
              ),
              const SizedBox(height: 12),
              _buildSuggestionRow(
                icon: Icons.lightbulb_outline_rounded,
                iconColor: const Color(0xFF2563EB),
                title: 'Recommended Action',
                description:
                    'Accept 342 Kgs as Partial, generate Carrier Damage Claim #CC-842, and auto-credit vendor invoice by €360.00.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Dismiss',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'AI recommendations applied to receipt ledger.',
                  ),
                  backgroundColor: Color(0xFF181513),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Apply AI Actions'),
          ),
        ],
      ),
    );
  }

  void _showCompleteReceivingModal() {
    if (_isSubmittingReceipt || _isLoading) return;

    final validationError = _validateReceiptSafety(isReceiveAll: false);
    if (validationError != null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: const Color(0xFFDC2626),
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
      ScaffoldMessenger.of(context).clearSnackBars();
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              color: Color(0xFF16A34A),
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Complete Receipt for ${widget.transferId}',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Completing this receipt will credit $_totalAdditionalCredit additional available unit(s) to $_destName inventory (Cumulative received: $_totalReceived, Outstanding: $_totalOutstanding).',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: const Color(0xFF374151),
                height: 1.4,
              ),
            ),
            if (_totalVariance < 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Variance Notice: ${_totalVariance.abs()} unit(s) recorded as discrepancy under receiving manifest.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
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
              if (_isSubmittingReceipt) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  _canManage &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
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

              // Immediately before mutation: re-validate safety and visible input
              final preMutationError = _validateReceiptSafety(isReceiveAll: false);
              if (preMutationError != null) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(preMutationError),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Acquire handler busy lock BEFORE first await to eliminate race windows
              _updateState(() {
                _isSubmittingReceipt = true;
              });

              final receipts = _items.map((i) => {
                'line_id': i.lineId!.trim(),
                'received_quantity': i.receivedQty,
              }).toList();

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive',
                  payload: {'lines': receipts},
                  baseline: {
                    'status': _currentStatus,
                    'lines': _items.map((i) => {
                      'lineId': i.lineId,
                      'baselineReceivedQty': i.baselineReceivedQty,
                    }).toList(),
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
                  });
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
              final postPersistBiz = CurrentBusinessService.instance.currentBusinessId;
              final postPersistLocGen = CurrentBusinessService.instance.locationGeneration;
              final postPersistUid = AuthService.instance.currentUser?.id;
              final postPersistPerm = _canManage;

              if (!mounted ||
                  postPersistBiz != capturedBizId ||
                  postPersistLocGen != capturedLocationGen ||
                  postPersistUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPersistPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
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
                final res = await _repo.receiveTransfer(
                  widget.transferId,
                  lineReceipts: receipts,
                );

                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                // Guard stale success callbacks
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }

                final rpcStatus = res['status']?.toString();
                final isPartial = (rpcStatus != null && rpcStatus == 'in_transit') ||
                    (_totalOutstanding > 0);
                final msg = isPartial
                    ? 'Partial receipt processed for ${widget.transferId} ($_totalAdditionalCredit additional units credited). Transfer remains in transit.'
                    : 'Receipt for ${widget.transferId} completed successfully ($_totalAdditionalCredit additional units credited).';

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCompleteReceiving?.call();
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
                      ? 'Receipt rejected: ${e.toString().replaceAll('Exception: ', '')}'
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
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Confirm Receipt'),
          ),
        ],
      ),
    );
  }

  void _showPrintReportModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            const Icon(
              Icons.print_outlined,
              color: Color(0xFF181513),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Receiving Report Preview',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'THREADSTOCK RECEIVING MANIFEST',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'PO: ${widget.transferId} • Supplier: ${widget.supplier}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'Location: ${widget.destName} (${widget.destDetails})',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'Logged By: ${widget.receivedBy} on ${widget.logTimestamp}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const Divider(height: 20),
                    for (final item in _items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item.name,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${item.receivedQty}/${item.expectedQty} ${item.unit} (${item.conditionStatus})',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Units Received:',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$_totalReceived / $_totalExpected Units',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF16A34A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Print job sent to thermal warehouse printer.'),
                  backgroundColor: Color(0xFF181513),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            icon: const Icon(Icons.print, size: 16),
            label: const Text('Print Manifest'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showReceiveAllRemainingDialog() {
    if (_isSubmittingReceipt || _isLoading) return;

    final validationError = _validateReceiptSafety(isReceiveAll: true);
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: const Color(0xFFDC2626),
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
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate receive-all: Active business and authenticated user session required.'),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Receive All Remaining Items?',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
        content: Text(
          'This explicit operator action will mark all remaining unreceived units as fully received in inventory.',
          style: GoogleFonts.inter(fontSize: 13.5, color: const Color(0xFF4B5563)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF64748B))),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isSubmittingReceipt) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  _canManage &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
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

              // Immediately before mutation: re-validate safety
              final preMutationError = _validateReceiptSafety(isReceiveAll: true);
              if (preMutationError != null) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(preMutationError),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Acquire handler busy lock BEFORE first await to eliminate race windows
              _updateState(() {
                _isSubmittingReceipt = true;
              });

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive_all',
                  payload: {'receive_all': true},
                  baseline: {
                    'status': _currentStatus,
                    'lines': _items.map((i) => {
                      'lineId': i.lineId,
                      'baselineReceivedQty': i.baselineReceivedQty,
                    }).toList(),
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
                  });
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
              final postPersistBiz = CurrentBusinessService.instance.currentBusinessId;
              final postPersistLocGen = CurrentBusinessService.instance.locationGeneration;
              final postPersistUid = AuthService.instance.currentUser?.id;
              final postPersistPerm = _canManage;

              if (!mounted ||
                  postPersistBiz != capturedBizId ||
                  postPersistLocGen != capturedLocationGen ||
                  postPersistUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPersistPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Receive-all dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _repo.receiveTransfer(
                  widget.transferId,
                  lineReceipts: null, // Explicit operator action: receive all remaining
                );

                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                // Guard stale success callbacks
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('All remaining units for ${widget.transferId} received successfully.'),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCompleteReceiving?.call();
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
                      ? 'Receipt rejected: ${e.toString().replaceAll('Exception: ', '')}'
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
                if (mounted) {
                  _updateState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm Receive All'),
          ),
        ],
      ),
    );
  }
}
