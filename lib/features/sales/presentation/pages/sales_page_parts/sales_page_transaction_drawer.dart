// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../sales_page.dart';

extension _SalesPageTransactionDrawer on _SalesPageState {
  void _onSalesChanged() {
    _loadTransactions();
  }

  void _resetHistoryScope() {
    _historyScopeGeneration++;
    if (_mode == SalesPageMode.saleDetail) {
      _mode = SalesPageMode.overview;
      widget.onTitleChanged?.call('Sales');
    }
    if (_selectedTab == 2 &&
        !AuthorizationService.instance.can('sales.refund')) {
      _selectedTab = 0;
    }
    _currentPage = 1;
    _selectedSaleId = '';
    _selectedRowIds.clear();
    _transactions = [];
    _saleReturns = [];
    _productImagesCache = {};
    _salesMetrics = SalesOverviewMetrics.empty;
    _serverTotal = null;
    _loadTransactions();
  }

  void _showPage(int page) {
    _updateState(() => _currentPage = page);
    _loadTransactions();
  }

  _SalesTransaction? get _selectedTransaction {
    try {
      return _transactions.firstWhere(
        (t) => t.id == _selectedSaleId || t.rawSaleId == _selectedSaleId,
      );
    } catch (_) {
      return null;
    }
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Text(
              message,
              style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showReturnDetailsDialog(_SalesTransaction tx) {
    final record = _saleReturns.where((r) {
      if (tx.returnId?.isNotEmpty == true) return r.id == tx.returnId;
      return r.number.isNotEmpty && r.number == (tx.returnNumber ?? tx.id);
    }).firstOrNull;
    if (record == null) {
      _showFeedback('Return details are unavailable. Refresh and try again.');
      return;
    }
    final scope = _historyScopeGeneration;
    ReturnDetailsDialog.show(
      context,
      saleReturn: record,
      imagesMap: _productImagesCache,
      onViewOriginalSale: () {
        if (mounted && scope == _historyScopeGeneration) {
          _openOriginalSale(record.saleId);
        }
      },
    );
  }

  void _openOriginalSale(String saleId) {
    if (saleId.isEmpty) return;
    _updateState(() {
      _selectedSaleId = saleId;
      _mode = SalesPageMode.saleDetail;
    });
    widget.onTitleChanged?.call('Sale $saleId');
  }

  Future<void> _openInvoiceForSale(String saleId) async {
    final businessId = CurrentBusinessService.instance.currentBusinessId ?? '';
    if (businessId.isEmpty) {
      _showFeedback('Please select a business first');
      return;
    }

    final tx = _transactions
        .where((t) => t.id == saleId || t.rawSaleId == saleId)
        .firstOrNull;
    final lookupId = (tx != null && tx.rawSaleId.isNotEmpty)
        ? tx.rawSaleId
        : saleId;

    final scope = _historyScopeGeneration;
    final invoice = await SalesRepository.instance.loadInvoiceData(
      businessId: businessId,
      saleId: lookupId,
    );

    if (!mounted || scope != _historyScopeGeneration) return;
    if (invoice != null) {
      unawaited(FullInvoicePreviewDialog.show(context: context, invoice: invoice));
    } else {
      _showFeedback('Invoice record not found for $saleId');
    }
  }

  Widget _buildPageNavButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: enabled ? onTap : null,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: enabled ? Colors.white : const Color(0xFFF7F5F0),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: enabled
                  ? const Color(0xFFDFD4C5)
                  : const Color(0xFFEFE8DE),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled ? const Color(0xFF1E1C1A) : const Color(0xFFB5ADA2),
          ),
        ),
      ),
    );
  }

  Widget _buildPageNumberButton({
    required int pageNumber,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF1E1C1A) : Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFFDFD4C5),
            ),
          ),
          child: Center(
            child: Text(
              '$pageNumber',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? Colors.white : const Color(0xFF5E574E),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTh(String title, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF7E766B),
        ),
      ),
    );
  }

  Widget _buildCheckbox({
    required bool value,
    required ValueChanged<bool?> onChanged,
  }) {
    return SizedBox(
      width: 18,
      height: 18,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        activeColor: const Color(0xFF1E1C1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: Color(0xFFCDC2B4), width: 1.2),
      ),
    );
  }

  // ========================================================
  // 4. RIGHT PANEL: SELECTED TRANSACTION DETAILS
  // ========================================================
  Widget _buildSelectedTransactionPanel(_SalesTransaction tx) {
    final lookupId = tx.rawSaleId.isNotEmpty ? tx.rawSaleId : tx.id;
    final purchasedMap = <String, int>{
      for (final it in tx.items)
        (it.saleItemId.isNotEmpty ? it.saleItemId : (it.variantId ?? it.title)):
            it.quantity,
    };
    final retStatus = saleReturnStatus(_saleReturns, lookupId, purchasedMap);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Selected Transaction + Close Button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Transaction',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                color: const Color(0xFF7E766B),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _updateState(() => _selectedSaleId = ''),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Sale Title + Status Pill (Responsive structure)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  tx.isReturn ? 'Return ${tx.id}' : 'Sale ${tx.id}',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              TransactionStatusBadge(status: tx.derivedStatus),
            ],
          ),
          const SizedBox(height: 16),

          // Key-Values
          _buildTxDetailRow('Customer', tx.customerName.replaceAll('\n', ' ')),
          const SizedBox(height: 10),
          _buildTxDetailRow('Location', tx.location),
          const SizedBox(height: 10),
          _buildTxDetailRow('Cashier', tx.cashier),
          const SizedBox(height: 10),
          _buildTxDetailRow('Payment', tx.paymentDetails),
          const SizedBox(height: 10),
          _buildTxDetailRow('Date & Time', tx.dateTime),
          const SizedBox(height: 10),
          _buildTxDetailRow('Return Status', retStatus),
          const SizedBox(height: 20),

          // Products Purchased
          Text(
            'Products Purchased (${tx.items.length})',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 12),

          // Product items list
          ...tx.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5EFE6),
                        border: Border.all(color: const Color(0xFFE8DFD3)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child:
                          (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                          ? Image.network(
                              item.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.inventory_2_outlined,
                                color: Color(0xFFBA8A55),
                                size: 20,
                              ),
                            )
                          : const Icon(
                              Icons.inventory_2_outlined,
                              color: Color(0xFFBA8A55),
                              size: 20,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.variantInfo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF7E766B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.price,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E1C1A),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 12),

          // Financial breakdown
          _buildBreakdownRow('Subtotal', tx.subtotal),
          const SizedBox(height: 6),
          _buildBreakdownRow('Recorded tax', tx.tax ?? 'Unavailable'),
          const SizedBox(height: 10),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Text(
                tx.totalWithTax,
                style: GoogleFonts.inter(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Primary CTA: View Sale Details
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF322316), Color(0xFF1C1814)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2E2014).withOpacity(0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final targetId = tx.rawSaleId.isNotEmpty
                      ? tx.rawSaleId
                      : tx.id;
                  _updateState(() {
                    _selectedSaleId = targetId;
                    _mode = SalesPageMode.saleDetail;
                  });
                  widget.onTitleChanged?.call('Sale ${tx.id}');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'View Sale Details',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Secondary CTA: Print Receipt
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openInvoiceForSale(
                  tx.rawSaleId.isNotEmpty ? tx.rawSaleId : tx.id,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.print_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Print Receipt',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Tertiary CTA: Return / Exchange (governed by ReturnAuthorizationPolicy)
          if (tx.transactionType != SalesTransactionType.returnTransaction) ...[
            Builder(
              builder: (context) {
                final permStatus = ReturnAuthorizationPolicy.instance
                    .evaluatePermission();
                final isFullyReturned =
                    tx.derivedStatus == 'Refunded' ||
                    tx.derivedStatus == 'Fully Returned';
                final canReturn =
                    permStatus == ReturnPermissionStatus.authorized &&
                    !isFullyReturned;
                final tooltipMsg = isFullyReturned
                    ? 'All items in this sale have already been returned.'
                    : permStatus == ReturnPermissionStatus.unauthorized
                    ? "Your role doesn't have permission to process returns."
                    : permStatus == ReturnPermissionStatus.error
                    ? 'Unable to verify return permission. Retry.'
                    : permStatus == ReturnPermissionStatus.loading
                    ? 'Verifying return permissions...'
                    : null;

                final buttonContent = Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: canReturn ? Colors.white : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: canReturn
                          ? const Color(0xFFF3C8C2)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: canReturn
                          ? () async {
                              final bizId =
                                  CurrentBusinessService
                                      .instance
                                      .currentBusinessId ??
                                  '';
                              final saleLookupId = tx.rawSaleId.isNotEmpty
                                  ? tx.rawSaleId
                                  : tx.id;
                              final res = await ReturnItemsDialog.show(
                                context,
                                businessId: bizId,
                                saleId: saleLookupId,
                              );
                              if (res != null && mounted) {
                                await _loadTransactions();
                              }
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              canReturn
                                  ? Icons.sync_rounded
                                  : Icons.lock_outline_rounded,
                              size: 16,
                              color: canReturn
                                  ? const Color(0xFFC2410C)
                                  : const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              permStatus == ReturnPermissionStatus.loading
                                  ? 'Verifying Permissions…'
                                  : 'Return / Exchange',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: canReturn
                                    ? const Color(0xFFC2410C)
                                    : const Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );

                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: tooltipMsg != null && !canReturn
                      ? Tooltip(
                          message: tooltipMsg,
                          waitDuration: const Duration(milliseconds: 300),
                          child: buttonContent,
                        )
                      : buttonContent,
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
