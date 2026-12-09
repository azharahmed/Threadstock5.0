// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_purchase_order_view.dart';

extension _CreatePoHeaderAndSearch on _CreatePurchaseOrderViewState {
  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Create Purchase Order',
          style: GoogleFonts.inter(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Select supplier, add items, and create a purchase order.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_dropdownError != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _dropdownError!,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF991B1B),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadDropdownData,
                  child: Text(
                    'Retry',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (!_isLoadingDropdowns && _suppliers.isEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No suppliers found for this business. A registered supplier is required before creating a purchase order.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (!_isLoadingDropdowns && _locations.isEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No active inventory locations found for this business. An active destination location is required.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final supplierField = _FieldBlock(
              label: 'SUPPLIER',
              child: _DropdownPill(
                value: _selectedSupplier,
                options: _supplierOptions,
                isLoading: _isLoadingDropdowns,
                placeholder: _isLoadingDropdowns
                    ? 'Loading suppliers...'
                    : (_suppliers.isEmpty
                        ? 'No active suppliers found'
                        : 'Select supplier'),
                icon: Icons.storefront_outlined,
                onChanged: (v) => _updateState(() => _selectedSupplier = v),
              ),
            );
            final shipToField = _FieldBlock(
              label: 'SHIP TO',
              child: _DropdownPill(
                value: _selectedShipTo,
                options: _warehouseOptions,
                isLoading: _isLoadingDropdowns,
                placeholder: _isLoadingDropdowns
                    ? 'Loading locations...'
                    : (_locations.isEmpty
                        ? 'No active locations found'
                        : 'Select destination'),
                icon: Icons.warehouse_outlined,
                onChanged: (v) {
                  _updateState(() => _selectedShipTo = v);
                  _loadCatalogVariants();
                },
              ),
            );
        final dateField = _FieldBlock(
          label: 'EXPECTED DATE',
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 15,
                  color: Color(0xFF181513),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _selectedDate,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: Color(0xFF64748B),
                ),
              ],
            ),
          ),
        );
        final refField = _FieldBlock(
          label: 'REFERENCE',
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.description_outlined,
                  size: 15,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _referenceController,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF181513),
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        if (constraints.maxWidth < 640) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: supplierField),
                  const SizedBox(width: 12),
                  Expanded(child: shipToField),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: dateField),
                  const SizedBox(width: 12),
                  Expanded(child: refField),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: supplierField),
            const SizedBox(width: 12),
            Expanded(child: shipToField),
            const SizedBox(width: 12),
            Expanded(child: dateField),
            const SizedBox(width: 12),
            Expanded(child: refField),
          ],
        );
      },
    ),
  ],
);
  }

  Widget _buildAIBanner() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: _aiRecommendationApplied
            ? const Color(0xFFF0FDF4)
            : const Color(0xFFFFFBF0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _aiRecommendationApplied
              ? const Color(0xFFBBF7D0)
              : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: _aiRecommendationApplied
                  ? const Color(0xFFDCFCE7)
                  : const Color(0xFFFEF3C7),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _aiRecommendationApplied
                  ? Icons.check_circle_rounded
                  : Icons.auto_awesome_rounded,
              size: 18,
              color: _aiRecommendationApplied
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFD97706),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _aiRecommendationApplied
                      ? 'AI Recommendation Applied'
                      : 'AI Prediction Recommendation',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _aiRecommendationApplied
                        ? const Color(0xFF16A34A)
                        : const Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _aiRecommendationApplied
                      ? 'Quantities updated to match AI-recommended replenishment levels.'
                      : 'Supply metrics analyze inventory balances and lead times to recommend replenishment orders.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF64748B),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (!_aiRecommendationApplied) ...[
            const SizedBox(width: 12),
            InkWell(
              onTap: _applyAIRecommendation,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Text(
                  'Apply Recommendation',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final query = _searchController.text.trim().toLowerCase();
    final matchingVariants = query.isEmpty
        ? <PurchasableVariant>[]
        : _catalogVariants
              .where((v) {
                return v.productName.toLowerCase().contains(query) ||
                    v.sku.toLowerCase().contains(query) ||
                    (v.barcode != null &&
                        v.barcode!.toLowerCase().contains(query)) ||
                    (v.color != null &&
                        v.color!.toLowerCase().contains(query)) ||
                    (v.size != null && v.size!.toLowerCase().contains(query)) ||
                    v.variantDisplay.toLowerCase().contains(query);
              })
              .take(6)
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search_rounded,
                      size: 17,
                      color: Color(0xFF94A3B8),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (_) => _updateState(() {}),
                        onSubmitted: (val) {
                          if (matchingVariants.isNotEmpty) {
                            _addVariantToLines(matchingVariants.first);
                            _searchController.clear();
                            _updateState(() {});
                          } else if (val.trim().isNotEmpty) {
                            _addScannedItem(val.trim());
                            _searchController.clear();
                          }
                        },
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF181513),
                        ),
                        decoration: InputDecoration(
                          hintText:
                              'Type product name, SKU or barcode to add PO line items...',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF94A3B8),
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (_searchController.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchController.clear();
                          _updateState(() {});
                        },
                        child: const Icon(
                          Icons.clear_rounded,
                          size: 16,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Scan Item button
            InkWell(
              onTap: _showScanItemDialog,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.qr_code_2_rounded,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Scan Item',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (matchingVariants.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: matchingVariants.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final v = matchingVariants[i];
                return ListTile(
                  dense: true,
                  title: Row(
                    children: [
                      Text(
                        v.productName,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          v.variantDisplay,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    'SKU: ${v.sku} • Cost: ₹${v.costPrice} • Stock: ${v.availableStock}',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                  trailing: const Icon(
                    Icons.add_circle_outline_rounded,
                    size: 18,
                    color: Color(0xFFB45309),
                  ),
                  onTap: () {
                    _addVariantToLines(v);
                    _searchController.clear();
                    _updateState(() {});
                  },
                );
              },
            ),
          ),
      ],
    );
  }
}
