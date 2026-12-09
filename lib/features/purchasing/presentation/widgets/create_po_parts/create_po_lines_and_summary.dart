// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_purchase_order_view.dart';

extension _CreatePoLinesAndSummary on _CreatePurchaseOrderViewState {
  void _onBusinessChanged() {
    if (!mounted) return;
    _updateState(() {
      _selectedSupplier = null;
      _selectedShipTo = null;
      _supplierOptions.clear();
      _warehouseOptions.clear();
      _suppliers = [];
      _locations = [];
      _dropdownError = null;
      _catalogVariants = const [];
      _lineItems.clear();
    });
    _loadDropdownData();
  }

  void _addVariantToLines(PurchasableVariant variant) {
    _updateState(() {
      final existingIndex = _lineItems.indexWhere(
        (item) =>
            item.variantId == variant.variantId ||
            (item.sku.toLowerCase() == variant.sku.toLowerCase() &&
                item.name.toLowerCase() == variant.productName.toLowerCase()),
      );
      if (existingIndex >= 0) {
        _lineItems[existingIndex].qtyOrder += 1;
      } else {
        _lineItems.add(
          _POLineItem(
            name: variant.productName,
            sku: variant.sku,
            variant: variant.variantDisplay,
            available: variant.availableStock,
            incoming: 0,
            aiRec: 20,
            qtyOrder: 1,
            unitCost: variant.costPrice,
            imageAsset: variant.imageUrl ?? '',
            productId: variant.productId,
            variantId: variant.variantId,
          ),
        );
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Added "${variant.productName} — ${variant.variantDisplay}" to line items.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _applyAIRecommendation() {
    _updateState(() {
      _aiRecommendationApplied = true;
      for (final item in _lineItems) {
        item.qtyOrder = item.aiRec;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('AI recommendation applied — quantities updated.'),
        backgroundColor: Color(0xFFB45309),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _addScannedItem(String code) {
    _updateState(() {
      final existingIndex = _lineItems.indexWhere(
        (item) =>
            item.sku.toLowerCase() == code.toLowerCase() ||
            item.name.toLowerCase().contains(code.toLowerCase()),
      );
      if (existingIndex >= 0) {
        _lineItems[existingIndex].qtyOrder += 1;
      } else {
        _lineItems.add(
          _POLineItem(
            name: code.startsWith('TH-') ? 'ThreadStock Product ($code)' : code,
            sku: code,
            variant: 'Standard',
            available: 10,
            incoming: 0,
            aiRec: 20,
            qtyOrder: 1,
            unitCost: 250,
            imageAsset: '',
          ),
        );
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Item "$code" added to line items.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildLineItemsTable() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'PO Line Items (${_lineItems.length})',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
            Row(
              children: [
                _TableActionBtn(
                  icon: Icons.add_rounded,
                  label: '+ Add Items',
                  color: const Color(0xFFB45309),
                  onTap: _showAddItemsDialog,
                ),
                const SizedBox(width: 8),
                _TableActionBtn(
                  icon: Icons.upload_file_outlined,
                  label: 'Import CSV',
                  color: const Color(0xFF475569),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.015),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            children: [
              // Table Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Checkbox(
                        value: _selectAll,
                        onChanged: (v) => _updateState(() {
                          _selectAll = v ?? false;
                          for (final item in _lineItems)
                            item.isSelected = _selectAll;
                        }),
                        activeColor: const Color(0xFF181513),
                        side: const BorderSide(
                          color: Color(0xFFCBD5E1),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(flex: 4, child: _Th('Product↑')),
                    Expanded(flex: 3, child: _Th('Variant / SKU↑')),
                    Expanded(flex: 2, child: _Th('Available')),
                    Expanded(flex: 2, child: _Th('Incoming')),
                    Expanded(flex: 2, child: _Th('AI Rec')),
                    Expanded(flex: 2, child: _Th('Qty Order')),
                    Expanded(flex: 2, child: _Th('Unit Cost')),
                    Expanded(flex: 2, child: _Th('Total Cost↑')),
                    const SizedBox(width: 24),
                  ],
                ),
              ),

              // Rows
              if (_lineItems.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      const Icon(
                        Icons.playlist_add_outlined,
                        size: 36,
                        color: Color(0xFFCBD5E1),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No PO line items added yet',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Use the search bar above or click "+ Add Items" to build this purchase order.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ..._lineItems.map(
                  (item) => ThreadStockHoverRow(
                    isSelected: item.isSelected,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    border: const Border(
                      bottom: BorderSide(color: Color(0xFFF1F5F9)),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: Checkbox(
                            value: item.isSelected,
                            onChanged: (v) => _updateState(() {
                              item.isSelected = v ?? false;
                              _selectAll = _lineItems.every(
                                (i) => i.isSelected,
                              );
                            }),
                            activeColor: const Color(0xFF181513),
                            side: const BorderSide(
                              color: Color(0xFFCBD5E1),
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Product
                        Expanded(
                          flex: 4,
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  color: const Color(0xFFF1F5F9),
                                  child: item.imageAsset.isNotEmpty
                                      ? (item.imageAsset.startsWith('http')
                                            ? Image.network(
                                                item.imageAsset,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    const Icon(
                                                      Icons
                                                          .image_not_supported_outlined,
                                                      size: 18,
                                                      color: Color(0xFF94A3B8),
                                                    ),
                                              )
                                            : Image.asset(
                                                item.imageAsset,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    const Icon(
                                                      Icons
                                                          .image_not_supported_outlined,
                                                      size: 18,
                                                      color: Color(0xFF94A3B8),
                                                    ),
                                              ))
                                      : const Icon(
                                          Icons.checkroom_rounded,
                                          size: 18,
                                          color: Color(0xFF94A3B8),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Variant/SKU
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.variant,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              Text(
                                item.sku,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Available
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${item.available}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),
                        // Incoming
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${item.incoming}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),
                        // AI Rec pill
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                              ),
                            ),
                            child: Text(
                              'Rec: ${item.aiRec}',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFB45309),
                              ),
                            ),
                          ),
                        ),
                        // Qty Order (editable)
                        Expanded(
                          flex: 2,
                          child: InkWell(
                            onTap: () => _showQtyEditor(item),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              height: 32,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${item.qtyOrder}',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Unit Cost
                        Expanded(
                          flex: 2,
                          child: Text(
                            '₹${item.unitCost}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),
                        // Total Cost
                        Expanded(
                          flex: 2,
                          child: Text(
                            '₹${item.totalCost.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),
                        // More menu
                        SizedBox(
                          width: 24,
                          child: Icon(
                            Icons.more_vert_rounded,
                            size: 18,
                            color: const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PO Summary',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 12),

        // Supplier card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SUPPLIER',
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: const Color(0xFF94A3B8),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.storefront_outlined,
                      size: 17,
                      color: Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedSupplier ?? 'Select a supplier',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF181513),
                          ),
                        ),
                        Text(
                          _suppliers
                                  .where((s) => s.name == _selectedSupplier)
                                  .firstOrNull
                                  ?.contactEmail ??
                              'Registered Supplier',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Cost breakdown
        _SummaryRow(
          'Subtotal ($_totalQty items)',
          '₹${_subtotal.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
        ),
        const SizedBox(height: 8),
        _SummaryRow(
          'Est. Freight & Shipping',
          '₹${_freight.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
        ),
        const SizedBox(height: 8),
        _SummaryRow(
          'Customs Duties & Taxes',
          '₹${_customs.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
        ),
        const SizedBox(height: 10),
        const Divider(color: Color(0xFFE2E8F0), height: 1),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Estimated Total Cost',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '₹${_estimatedTotal.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Exchange rates note
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBF0),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Exchange rates calculated dynamically based on current EUR to INR metrics.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (_lineItems.isEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 16,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Add at least one item',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

        // Buttons
        SizedBox(
          width: double.infinity,
          height: 42,
          child: Tooltip(
            message: _submitValidationMessage(),
            child: ElevatedButton(
              onPressed: _canSubmitOrder ? _showCreateOrderConfirmation : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Create PO',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 42,
          child: Tooltip(
            message: _submitValidationMessage(),
            child: OutlinedButton(
              onPressed: _canSubmitOrder
                  ? () => _submitOrder(isDraft: true)
                  : null,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Save Draft',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
