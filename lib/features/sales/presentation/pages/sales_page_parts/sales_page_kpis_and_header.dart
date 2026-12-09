// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../sales_page.dart';

extension _SalesPageKpisAndHeader on _SalesPageState {
  // ========================================================
  // 1. HEADER ROW: Sales Overview + Export & New Sale CTAs
  // ========================================================
  Widget _buildHeader() {
    return ThreadStockPageHeader(
      title: 'Sales Overview',
      subtitle: 'Track transactions, returns and customer activity',
      actions: [
        // Export
        if (AuthorizationService.instance.can('insights.export')) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.92),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () => _showFeedback('Exporting sales activity log...'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.file_upload_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Export',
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
        ],

        // New Sale
        if (AuthorizationService.instance.can('sales.create'))
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1C1A),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1C1A).withOpacity(0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () {
                  _updateState(() {
                    _mode = SalesPageMode.newSale;
                  });
                  widget.onTitleChanged?.call('New Sale');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'New Sale',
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
      ],
    );
  }

  // ========================================================
  // 2. TOP 4 KPI CARDS
  // ========================================================
  Widget _buildKpiMetricsRow() {
    final netSales = _salesMetrics.netSalesMinor / 100.0;
    final grossSales = _salesMetrics.grossSalesMinor / 100.0;
    final merchandiseReturns = _salesMetrics.returnsSubtotalMinor / 100.0;
    final ordersCount = _salesMetrics.ordersCount;
    final aov = _salesMetrics.aovMinor / 100.0;
    final returnCount = _salesMetrics.returnsTodayCount;
    final refundTotalMinor = _salesMetrics.refundTotalMinor;

    final card1 = _buildTopKpiBox(
      icon: Icons.currency_rupee_rounded,
      iconBg: const Color(0xFFFAF4EA),
      iconColor: const Color(0xFF9E6516),
      label: 'NET SALES TODAY',
      value: _SalesPageState._salFormatCurrency(netSales),
      trendText:
          'Gross ${_SalesPageState._salFormatCurrency(grossSales)} • Returns ${_SalesPageState._salFormatCurrency(merchandiseReturns)}',
      trendSubtext: 'merchandise',
      isPositive: true,
      trendTextColor: const Color(0xFF7E766B),
    );
    final card2 = _buildTopKpiBox(
      icon: Icons.shopping_cart_outlined,
      iconBg: const Color(0xFFFAF4EA),
      iconColor: const Color(0xFF9E6516),
      label: 'ORDERS',
      value: '$ordersCount',
      trendText: '$ordersCount today',
      trendSubtext: ordersCount > 0 ? 'completed' : 'no orders',
      isPositive: true,
      trendTextColor: const Color(0xFF7E766B),
    );
    final card3 = _buildAovKpiBox(aov, ordersCount);
    final card4 = _buildReturnsKpiBox(returnCount, refundTotalMinor);

    final kpiRow = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 1050) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 14),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 14),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: card1),
            const SizedBox(width: 14),
            Expanded(child: card2),
            const SizedBox(width: 14),
            Expanded(child: card3),
            const SizedBox(width: 14),
            Expanded(child: card4),
          ],
        );
      },
    );

    if (_metricsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCA5A5)),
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
                    'Failed to load live sales overview metrics from server. Showing last known or empty figures.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF991B1B),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadTransactions,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
          kpiRow,
        ],
      );
    }

    return kpiRow;
  }

  Widget _buildTopKpiBox({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
    required String trendText,
    required String trendSubtext,
    required bool isPositive,
    Color? trendTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: Icon(icon, size: 14, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    trendText,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color:
                          trendTextColor ??
                          (isPositive
                              ? const Color(0xFF1F7A46)
                              : const Color(0xFFB83A28)),
                    ),
                  ),
                  Text(
                    trendSubtext,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF8A8275),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAovKpiBox(double aov, int ordersCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  size: 14,
                  color: Color(0xFF9E6516),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AVERAGE ORDER VALUE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                ordersCount > 0 ? _SalesPageState._salFormatCurrency(aov) : '—',
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: ordersCount > 0
                      ? const Color(0xFFE9F6EE)
                      : const Color(0xFFF3EFEA),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  ordersCount > 0 ? 'Healthy' : 'No orders today',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ordersCount > 0
                        ? const Color(0xFF1F7A46)
                        : const Color(0xFF7E766B),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReturnsKpiBox(int returnCount, int refundTotalMinor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 14,
                  color: Color(0xFF9E6516),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'RETURNS TODAY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '$returnCount',
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF3E8),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  refundTotalMinor > 0
                      ? '${_SalesPageState._salFormatCurrency(refundTotalMinor / 100.0)} refunded'
                      : (returnCount > 0 ? 'Attention' : '—'),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF9E6516),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 3. MAIN SALES TRANSACTIONS TABLE CARD
  // ========================================================
  Widget _buildTableCard() {
    final allFiltered = _serverTotal == null
        ? _filteredTransactions
        : _transactions;
    final totalRecords = _serverTotal ?? allFiltered.length;
    final pageCount = totalRecords == 0 ? 0 : (totalRecords / _pageSize).ceil();

    if (_currentPage > pageCount && pageCount > 0) {
      _currentPage = pageCount;
    } else if (_currentPage < 1 && pageCount > 0) {
      _currentPage = 1;
    }

    final startIndex = totalRecords == 0 ? 0 : (_currentPage - 1) * _pageSize;
    final endIndex = (startIndex + _pageSize) > totalRecords
        ? totalRecords
        : (startIndex + _pageSize);
    final pagedTransactions = totalRecords == 0
        ? <_SalesTransaction>[]
        : _serverTotal == null
        ? allFiltered.sublist(startIndex, endIndex)
        : allFiltered;

    final visibleReturnIds = {
      for (final transaction in pagedTransactions)
        if (transaction.isReturn) transaction.returnId ?? transaction.id,
    };
    final scope = _historyScopeGeneration;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Filter Toolbar Row: Tabs + Search + Filter Button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Row(
                  children: [
                    _buildTabButton('All Sales', 0),
                    if (AuthorizationService.instance.can('sales.refund')) ...[
                      const SizedBox(width: 8),
                      _buildTabButton('Returns', 1),
                      const SizedBox(width: 8),
                      _buildTabButton('Exchanges', 2),
                    ],
                  ],
                ),
                const Spacer(),
                // Search Input Field
                Container(
                  width: 250,
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF7F2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFDFD4C5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        size: 15,
                        color: Color(0xFF8A8275),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search by ID, customer, item...',
                            hintStyle: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF9E958A),
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      if (_searchController.text.isNotEmpty)
                        GestureDetector(
                          onTap: () => _searchController.clear(),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Color(0xFF8A8275),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFEDE5DA), height: 1),

          if (_selectedTab == 1)
            SaleReturnsTable(
              returns: _saleReturns
                  .where(
                    (r) =>
                        visibleReturnIds.contains(r.id) ||
                        visibleReturnIds.contains(r.number),
                  )
                  .toList(),
              loading: _isLoadingSaleReturns,
              error: _saleReturnsError,
              search: _serverTotal == null ? _searchController.text : '',
              imagesMap: _productImagesCache,
              onRetry: _loadTransactions,
              onViewOriginalSale: (saleId) {
                if (mounted && scope == _historyScopeGeneration)
                  _openOriginalSale(saleId);
              },
            )
          else if (_selectedTab == 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 40,
                      color: Color(0xFFC5B8A5),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No exchanges yet',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Exchange transactions and item swaps will be recorded here.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF9E958A),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            // Enclose Table in responsive LayoutBuilder to stretch across card width
            LayoutBuilder(
              builder: (context, tableConstraints) {
                const minWidth = 980.0;
                final targetWidth = tableConstraints.maxWidth > minWidth
                    ? tableConstraints.maxWidth
                    : minWidth;

                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: targetWidth,
                    child: Column(
                      children: [
                        // Table Header Row
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFCFAF7),
                            border: Border(
                              bottom: BorderSide(
                                color: Color(0xFFEDE5DA),
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              _buildCheckbox(
                                value:
                                    _selectedRowIds.length ==
                                        pagedTransactions.length &&
                                    pagedTransactions.isNotEmpty,
                                onChanged: (val) {
                                  _updateState(() {
                                    if (val == true) {
                                      _selectedRowIds.addAll(
                                        pagedTransactions.map((t) => t.id),
                                      );
                                    } else {
                                      _selectedRowIds.clear();
                                    }
                                  });
                                },
                              ),
                              const SizedBox(width: 12),
                              _buildTh('Transaction', flex: 3),
                              _buildTh('Customer', flex: 2),
                              _buildTh('Product & Items', flex: 5),
                              _buildTh('Location', flex: 2),
                              _buildTh('Payment', flex: 2),
                              _buildTh('Total', flex: 2),
                              _buildTh('Status', flex: 2),
                              _buildTh('Time', flex: 2),
                              const SizedBox(
                                width: 44,
                                child: Center(
                                  child: Text(
                                    'Action',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF8A8275),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                            ],
                          ),
                        ),

                        // Table Rows
                        if (_isLoadingTransactions)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFBA8A55),
                              ),
                            ),
                          )
                        else if (_transactionsError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 48,
                              horizontal: 24,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    size: 32,
                                    color: Color(0xFFEF4444),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _transactionsError!,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextButton.icon(
                                    onPressed: () {
                                      _loadTransactions();
                                    },
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (_searchController.text.trim().isNotEmpty &&
                            pagedTransactions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF5EDE1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.search_off_rounded,
                                      size: 24,
                                      color: Color(0xFFBA8A55),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No transactions matching "${_searchController.text.trim()}"',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Try adjusting your search terms or filters.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF7E766B),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      _searchController.clear();
                                    },
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 14,
                                    ),
                                    label: const Text('Clear search'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (pagedTransactions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF5EDE1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 24,
                                      color: Color(0xFFBA8A55),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No sales transactions yet',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Completed sales will appear here.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF7E766B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          ...pagedTransactions.map((tx) {
                            final isRowSelected =
                                _selectedSaleId == tx.id ||
                                _selectedSaleId == tx.rawSaleId;
                            final isChecked = _selectedRowIds.contains(tx.id);

                            return ThreadStockHoverRow(
                              isSelected: isRowSelected,
                              onTap: () {
                                if (tx.isReturn) {
                                  _showReturnDetailsDialog(tx);
                                } else {
                                  _updateState(() => _selectedSaleId = tx.id);
                                }
                              },
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              border: const Border(
                                bottom: BorderSide(
                                  color: Color(0xFFF1EAE0),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildCheckbox(
                                    value: isChecked,
                                    onChanged: (val) {
                                      _updateState(() {
                                        if (val == true) {
                                          _selectedRowIds.add(tx.id);
                                        } else {
                                          _selectedRowIds.remove(tx.id);
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 12),

                                  // Transaction (Sale ID or Return ID)
                                  Expanded(
                                    flex: 3,
                                    child: tx.isReturn
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons
                                                        .keyboard_return_rounded,
                                                    size: 14,
                                                    color: Color(0xFFC2410C),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      tx.returnNumber ?? tx.id,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: GoogleFonts.inter(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: const Color(
                                                          0xFFC2410C,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Sale ${tx.rawSaleId.isNotEmpty ? tx.rawSaleId : '—'}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.inter(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w400,
                                                  color: const Color(
                                                    0xFF8A8275,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : Text(
                                            tx.id,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF1E1C1A),
                                            ),
                                          ),
                                  ),

                                  // Customer Name
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx.customerName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF2A2520),
                                        height: 1.2,
                                      ),
                                    ),
                                  ),

                                  // Product & Items (Rich Display: Thumbnail + Name + Variant + More Badge)
                                  Expanded(
                                    flex: 5,
                                    child: ProductVariantPreview(
                                      imageUrl: tx.primaryImageUrl,
                                      productName: tx.primaryProductName,
                                      variantTitle: tx.primaryVariantInfo,
                                      moreCount: tx.itemCount > 1
                                          ? tx.itemCount - 1
                                          : 0,
                                      isReturn: tx.isReturn,
                                    ),
                                  ),

                                  // Location
                                  Expanded(
                                    flex: 2,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.storefront_outlined,
                                            size: 13,
                                            color: Color(0xFFBA8A55),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              tx.location,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w400,
                                                color: const Color(0xFF4A443C),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  // Payment Method
                                  Expanded(
                                    flex: 2,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Text(
                                        tx.paymentMethod,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: const Color(0xFF5E574E),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Total Amount
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        MoneyAmount(
                                          amount: tx.rawTotal,
                                          isReturn: tx.isReturn,
                                        ),
                                        if (tx.isSale &&
                                            tx.returnedAmountMinor > 0) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Returned ${_SalesPageState._salFormatCurrency(tx.returnedAmountMinor / 100.0)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                              color: const Color(0xFFB45309),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  // Status Pill
                                  Expanded(
                                    flex: 2,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: TransactionStatusBadge(
                                        status: tx.derivedStatus,
                                      ),
                                    ),
                                  ),

                                  // Time
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx.time,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w400,
                                        color: const Color(0xFF7E766B),
                                      ),
                                    ),
                                  ),

                                  // Dedicated Trailing Action
                                  const Padding(
                                    padding: EdgeInsets.only(right: 14),
                                    child: SizedBox(
                                      width: 44,
                                      child: Center(
                                        child: Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: Color(0xFF8A8275),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                );
              },
            ),

          if (_selectedTab != 2)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _isLoadingTransactions
                        ? 'Loading transactions...'
                        : totalRecords == 0
                        ? 'Showing 0 of 0 transactions'
                        : 'Showing ${startIndex + 1}\u2013$endIndex of $totalRecords transactions',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF7E766B),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Previous Page Button
                          _buildPageNavButton(
                            icon: Icons.chevron_left_rounded,
                            enabled: _currentPage > 1,
                            onTap: () {
                              if (_currentPage > 1) {
                                _showPage(_currentPage - 1);
                              }
                            },
                          ),
                          const SizedBox(width: 6),

                          // Numbered Page Buttons
                          if (pageCount > 0) ...[
                            for (final p in {
                              1,
                              if (_currentPage > 1) _currentPage - 1,
                              _currentPage,
                              if (_currentPage < pageCount) _currentPage + 1,
                              pageCount,
                            }) ...[
                              _buildPageNumberButton(
                                pageNumber: p,
                                isActive: p == _currentPage,
                                onTap: () {
                                  if (p != _currentPage) {
                                    _showPage(p);
                                  }
                                },
                              ),
                              if (p < pageCount) const SizedBox(width: 6),
                            ],
                          ],

                          const SizedBox(width: 6),
                          // Next Page Button
                          _buildPageNavButton(
                            icon: Icons.chevron_right_rounded,
                            enabled: _currentPage < pageCount,
                            onTap: () {
                              if (_currentPage < pageCount) {
                                _showPage(_currentPage + 1);
                              }
                            },
                          ),
                          const SizedBox(width: 12),

                          // Dropdown: page size selector
                          PopupMenuButton<int>(
                            initialValue: _pageSize,
                            onSelected: (val) {
                              _updateState(() {
                                _pageSize = val;
                                _currentPage = 1;
                              });
                              _loadTransactions();
                            },
                            tooltip: 'Records per page',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFDFD4C5),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '$_pageSize per page',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 14,
                                    color: Color(0xFF8A8275),
                                  ),
                                ],
                              ),
                            ),
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 10,
                                child: Text('10 per page'),
                              ),
                              PopupMenuItem(
                                value: 25,
                                child: Text('25 per page'),
                              ),
                              PopupMenuItem(
                                value: 50,
                                child: Text('50 per page'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabButton(String label, int index) {
    final isSelected = _selectedTab == index;

    return InkWell(
      onTap: () {
        if (_selectedTab == index) return;
        _selectedTab = index;
        _currentPage = 1;
        _selectedSaleId = '';
        _loadTransactions();
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF1E1C1A) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF6B6358),
          ),
        ),
      ),
    );
  }
}
