// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../receive_transfer_view.dart';

extension _ReceiveTransferSummaryAndActions on _ReceiveTransferViewState {
  bool get _canManage {
    if (widget.authorizationService != null) {
      return widget.authorizationService!.can('transfers.manage');
    }
    return AuthorizationService.instance.can('transfers.manage');
  }

  bool get _isTerminalStatus {
    final s = _currentStatus.trim().toLowerCase();
    return s == 'received' || s == 'completed' || s == 'cancelled';
  }

  void _handleBusinessServiceChange() {
    if (mounted) {
      _updateState(() {
        _contextGeneration++;
        _checkUnresolvedOperation();
      });
      if (widget.initialItems == null || widget.initialItems!.isEmpty) {
        _loadTransferDetails();
      }
    }
  }

  void _syncControllers() {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    _qtyControllers.clear();
    for (int i = 0; i < _items.length; i++) {
      _qtyControllers[i] = TextEditingController(
        text: '${_items[i].receivedQty}',
      );
    }
  }

  void _toggleSelectAll(bool? val) {
    _updateState(() {
      _selectAll = val ?? false;
      for (final item in _items) {
        item.isSelected = _selectAll;
      }
    });
  }

  String? _validateReceiptSafety({required bool isReceiveAll}) {
    if (!_canManage) {
      return 'Unauthorized: transfer management permission required.';
    }
    if (_isTerminalStatus) {
      return 'Cannot receive transfer: transfer is already in ${_currentStatus.toUpperCase()} status.';
    }
    if (_items.isEmpty) {
      return 'Cannot submit receipt with no line items present.';
    }

    for (int i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (!isReceiveAll) {
        final ctrl = _qtyControllers[i];
        final visibleText = ctrl?.text.trim() ?? '';
        if (visibleText.isEmpty) {
          item.receivedQty = -1;
          return "Validation error: received quantity for '${item.name}' cannot be empty.";
        }
        final parsed = int.tryParse(visibleText);
        if (parsed == null) {
          item.receivedQty = -1;
          return "Validation error: received quantity '$visibleText' for '${item.name}' is not a valid number.";
        }
        if (parsed < 0) {
          item.receivedQty = -1;
          return "Validation error: received quantity cannot be negative for '${item.name}'.";
        }
        if (parsed < item.baselineReceivedQty) {
          return "Validation error: cumulative received ($parsed) cannot decrease below previously credited baseline (${item.baselineReceivedQty}) for '${item.name}'.";
        }
        final maxPermissible = item.expectedQty - item.recoveredQty;
        if (parsed > maxPermissible) {
          return "Validation error: cumulative received ($parsed) exceeds maximum permissible quantity ($maxPermissible) for '${item.name}'.";
        }
        item.receivedQty = parsed;
      }

      final lid = item.lineId?.trim();
      if (!isReceiveAll && (lid == null || lid.isEmpty || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(lid))) {
        return "Submission blocked: Line item '${item.name}' (${item.sku}) is missing a valid line UUID. Cannot submit malformed receipt payload.";
      }
    }

    final hasUnsupportedCondition = _items.any(
      (i) =>
          (isReceiveAll || i.receivedQty > 0) &&
          (i.conditionStatus.toLowerCase().contains('damaged') ||
              i.conditionStatus.toLowerCase().contains('wrong')),
    );
    if (hasUnsupportedCondition) {
      if (isReceiveAll) {
        return 'Cannot receive all remaining: items marked as damaged or wrong item cannot be credited to available stock. Resolve damaged items before completing receipt.';
      } else {
        return 'Cannot submit receipt: damaged or wrong items cannot be received into available stock. Please set received quantity to 0 or condition to Good Condition.';
      }
    }

    return null;
  }

  Future<void> _handleNavigateBack() async {
    if (_isSubmittingReceipt) return;
    if (_hasDirtyReceiptState) {
      final shouldDiscard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: const Text('Discard Unsaved Receiving Progress?'),
          content: const Text(
            'You have recorded item receipts that have not been submitted. Navigating away will lose these unsaved counts.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Editing'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (shouldDiscard != true) return;
    }
    if (!mounted) return;
    if (widget.onNavigateBack != null) {
      widget.onNavigateBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Widget _buildInfoCardItem({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFFFBF4EB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: const Color(0xFF92400E)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B7280),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Dashed Scan Container
  Widget _buildDashedScanButton() {
    return InkWell(
      onTap: _showScanItemsModal,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB).withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFFFDE68A),
            style: BorderStyle.solid,
            width: 1.2,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.add_box_outlined,
              size: 18,
              color: Color(0xFFB45309),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Scan next item or click to add another item',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                '⌘ + Enter',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 4. AI Helper Card
  Widget _buildAiHelperCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Sparkle icon
          const Icon(Icons.auto_awesome, color: Color(0xFFD97706), size: 22),
          const SizedBox(width: 14),

          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Helper',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 8),
                _buildAiCheckItem('Auto-matched 2 of 2 items from PO'),
                const SizedBox(height: 6),
                _buildAiCheckItem('Detected 1 discrepancy (8 Kgs short)'),
                const SizedBox(height: 6),
                _buildAiCheckItem('Verified item conditions'),
              ],
            ),
          ),
          const SizedBox(width: 16),

          // View AI Suggestions Button
          OutlinedButton(
            onPressed: _showAiSuggestionsModal,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB45309),
              side: const BorderSide(color: Color(0xFFF59E0B)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              textStyle: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Text('View AI Suggestions'),
                SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiCheckItem(String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF86EFAC)),
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 11,
            color: Color(0xFF16A34A),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF374151),
            ),
          ),
        ),
      ],
    );
  }

  // 5. Right Sidebar: Receipt Summary Card
  Widget _buildReceiptSummaryCard() {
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
          Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Receipt Summary',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Verify Rate
          _buildSummaryRow(
            label: 'Verify Rate',
            value: '$_verifiedCount / ${_items.length} Verified',
          ),
          const SizedBox(height: 12),

          // Total Expected Units
          _buildSummaryRow(
            label: 'Total Expected Units',
            value: '$_totalExpected Units',
          ),
          const SizedBox(height: 12),

          // Total Received
          _buildSummaryRow(
            label: 'Total Received',
            value: '$_totalReceived Units',
            valueColor: const Color(0xFF16A34A),
          ),
          const SizedBox(height: 12),

          // Total Outstanding
          _buildSummaryRow(
            label: 'Total Outstanding',
            value: '$_totalOutstanding Units',
            valueColor: _totalOutstanding > 0 ? const Color(0xFFD97706) : const Color(0xFF16A34A),
          ),
          const SizedBox(height: 12),

          // Variance
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Variance',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _totalVariance < 0
                      ? const Color(0xFFFEE2E2)
                      : (_totalVariance > 0
                            ? const Color(0xFFE0E7FF)
                            : const Color(0xFFDCFCE7)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _totalVariance == 0 ? '0 Units' : '$_totalVariance Units',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _totalVariance < 0
                        ? const Color(0xFFDC2626)
                        : (_totalVariance > 0
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF16A34A)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 6. Right Sidebar: Discrepancy Notes Card
  Widget _buildDiscrepancyNotesCard() {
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
          Row(
            children: [
              const Icon(
                Icons.edit_note_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Discrepancy Notes',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: TextField(
              controller: _discrepancyNotesController,
              maxLines: 3,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF374151),
                height: 1.4,
              ),
              decoration: const InputDecoration.collapsed(
                hintText: 'Enter any notes or comments about received items...',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 7. Right Sidebar: Log Received By Card
  Widget _buildLogReceivedByCard() {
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
          Row(
            children: [
              const Icon(
                Icons.person_outline_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Log Received By',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // User Selector Dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.account_circle_outlined,
                  size: 20,
                  color: Color(0xFF4B5563),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.receivedBy,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF9CA3AF),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Timestamp Row
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: Color(0xFF6B7280),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.logTimestamp,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 8. Action Buttons
  Widget _buildActionButtons() {
    final canMutate = !_isLoading &&
        _errorMessage == null &&
        !_isNotFound &&
        _items.isNotEmpty &&
        !_isTerminalStatus &&
        !_isSubmittingReceipt &&
        _unresolvedOp == null &&
        !_hasForeignLock;

    return Column(
      children: [
        if (_isTerminalStatus) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF475569)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This transfer is ${_currentStatus.toUpperCase()}. Receipts are locked.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Complete Receipt - Always executes the guarded line-receipt workflow
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: canMutate ? _showCompleteReceivingModal : null,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: _isSubmittingReceipt
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Complete Receipt'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xFFCBD5E1),
              disabledForegroundColor: const Color(0xFF94A3B8),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Save as Partial
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _isSubmittingReceipt
                ? null
                : () {
                    widget.onSaveDraft?.call();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Draft saved: Partial receiving saved to system.',
                        ),
                        backgroundColor: Color(0xFF181513),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
            icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
            label: const Text('Save as Partial'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF111827),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Print Receiving Report
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _isSubmittingReceipt
                ? null
                : (widget.onPrintReport ?? _showPrintReportModal),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Print Receiving Report'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF111827),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Explicit Operator Intent: Receive All Remaining (NULL payload)
        SizedBox(
          width: double.infinity,
          height: 40,
          child: TextButton.icon(
            onPressed: canMutate ? _showReceiveAllRemainingDialog : null,
            icon: const Icon(Icons.done_all_rounded, size: 16),
            label: const Text('Receive All Remaining'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF475569),
              disabledForegroundColor: const Color(0xFFCBD5E1),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: Color(0xFFDC2626)),
            const SizedBox(height: 16),
            Text(
              'Failed to load transfer manifest',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'An unexpected error occurred while loading transfer lines.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loadTransferDetails,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotFoundView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_rounded, size: 48, color: Color(0xFF94A3B8)),
            const SizedBox(height: 16),
            Text(
              'Transfer Not Found or Inaccessible',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'The requested stock transfer could not be found or you do not have permission to view it.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
            ),
            const SizedBox(height: 20),
            if (widget.onNavigateBack != null)
              ElevatedButton(
                onPressed: widget.onNavigateBack,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Back to Transfers'),
              ),
          ],
        ),
      ),
    );
  }
}
