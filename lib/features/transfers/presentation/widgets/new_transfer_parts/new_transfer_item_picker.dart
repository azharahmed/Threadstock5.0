// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../new_stock_transfer_view.dart';

extension _NewTransferItemPicker on NewStockTransferViewState {
  Widget _buildPickerSearchList({
    required TextEditingController searchController,
    required FocusNode searchFocusNode,
    required ValueChanged<String> onSearchChanged,
    required VoidCallback onScanTap,
    required String selectedFilter,
    required ValueChanged<String> onFilterChanged,
    required int allVariantsCount,
    required List<TransferPickableVariant> visibleVariants,
    required int focusedIndex,
    required String rawQuery,
    required String fromLocation,
    required ValueChanged<TransferPickableVariant> onSelectVariant,
    bool isLoading = false,
    String? loadError,
    VoidCallback? onRetry,
    bool hasTransferableStock = true,
  }) {
    final filters = ['All', 'In Stock', 'Low Stock'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        // Search & Scan Row
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('transfer_item_search_field'),
                controller: searchController,
                focusNode: searchFocusNode,
                onChanged: onSearchChanged,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: 'Search product, SKU or barcode...',
                  hintStyle: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF94A3B8),
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: Color(0xFF94A3B8),
                  ),
                  suffixIcon: searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 16),
                          color: const Color(0xFF94A3B8),
                          onPressed: () {
                            searchController.clear();
                            onSearchChanged('');
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onScanTap,
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                size: 16,
                color: Color(0xFFB45309),
              ),
              label: Text(
                'Scan',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB45309),
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFFDE68A)),
                backgroundColor: const Color(0xFFFFFBEB),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Quick Filter Chips
        Row(
          children: filters.map((f) {
            final isSelected = selectedFilter == f;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(f),
                selected: isSelected,
                onSelected: (_) => onFilterChanged(f),
                selectedColor: const Color(0xFF181513),
                labelStyle: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF475569),
                ),
                backgroundColor: const Color(0xFFF1F5F9),
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),

        // Results Section
        Expanded(
          child: Builder(
            builder: (_) {
              if (isLoading) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Loading inventory from $fromLocation...',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (loadError != null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Unable to load transferable inventory',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          loadError == 'Unable to load transferable inventory'
                              ? 'Please check your connection and try again.'
                              : loadError,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          key: const Key('transfer_picker_retry_btn'),
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retry'),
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
                  ),
                );
              }

              if (allVariantsCount == 0 ||
                  !hasTransferableStock ||
                  (visibleVariants.isEmpty && rawQuery.isEmpty && selectedFilter == 'All')) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.warehouse_outlined,
                          size: 40,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No stock is available to transfer from $fromLocation.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              if (visibleVariants.isEmpty && rawQuery.isNotEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.search_off_rounded,
                          size: 36,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No matching inventory found',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Try a product name, SKU, barcode, color or size.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              if (visibleVariants.isEmpty && selectedFilter != 'All') {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.filter_alt_off_rounded,
                          size: 36,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No $selectedFilter inventory found',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Try selecting "All" or a different filter.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: visibleVariants.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                itemBuilder: (context, idx) {
                  final v = visibleVariants[idx];
                  final isFocused = idx == focusedIndex;
                  final isOos = v.isOutOfStock;

                  return Opacity(
                    opacity: isOos ? 0.55 : 1.0,
                    child: InkWell(
                      onTap: () => onSelectVariant(v),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isFocused
                              ? const Color(0xFFFFFBF0)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: isFocused
                              ? Border.all(color: const Color(0xFFFDE68A))
                              : null,
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                width: 38,
                                height: 38,
                                color: const Color(0xFFF1F5F9),
                                child:
                                    (v.imageUrl != null &&
                                        v.imageUrl!.isNotEmpty)
                                    ? (v.imageUrl!.startsWith('http')
                                          ? Image.network(
                                              v.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.checkroom_rounded,
                                                    size: 18,
                                                    color: Color(0xFF94A3B8),
                                                  ),
                                            )
                                          : Image.asset(
                                              v.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.checkroom_rounded,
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
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          v.productName,
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF0F172A),
                                          ),
                                          overflow: TextOverflow.ellipsis,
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
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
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
                                  const SizedBox(height: 2),
                                  Text(
                                    'SKU: ${v.sku}${v.barcode != null && v.barcode!.isNotEmpty ? " • Barcode: ${v.barcode}" : ""}',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isOos
                                        ? const Color(0xFFFEF2F2)
                                        : const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isOos
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFFBBF7D0),
                                    ),
                                  ),
                                  child: Text(
                                    isOos
                                        ? 'Out of stock at $fromLocation'
                                        : '${v.availableAtSource} available',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isOos
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF16A34A),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPickerSelectedItemView({
    required TransferPickableVariant selectedVariant,
    required TransferManifestItem? existingItem,
    required TextEditingController qtyController,
    required FocusNode qtyFocusNode,
    required String fromLocation,
    required int enteredQty,
    required bool isQtyValid,
    required VoidCallback onChangeItem,
    required VoidCallback onQtyChanged,
  }) {
    final remainingStock = selectedVariant.availableAtSource - enteredQty;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Item',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              TextButton.icon(
                onPressed: onChangeItem,
                icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                label: const Text('Change Item'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFB45309),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Selected item card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBF0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 46,
                    height: 46,
                    color: Colors.white,
                    child:
                        (selectedVariant.imageUrl != null &&
                            selectedVariant.imageUrl!.isNotEmpty)
                        ? (selectedVariant.imageUrl!.startsWith('http')
                              ? Image.network(
                                  selectedVariant.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 22,
                                    color: Color(0xFF94A3B8),
                                  ),
                                )
                              : Image.asset(
                                  selectedVariant.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 22,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ))
                        : const Icon(
                            Icons.checkroom_rounded,
                            size: 22,
                            color: Color(0xFF94A3B8),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              selectedVariant.productName,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Text(
                              selectedVariant.variantDisplay,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'SKU: ${selectedVariant.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Available at $fromLocation: ${selectedVariant.availableAtSource} units',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Duplicate in manifest notice (Requirement 11)
          if (existingItem != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${selectedVariant.productName} — ${selectedVariant.variantDisplay} is already in this transfer (current qty: ${existingItem.transferQty}).',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Transfer Quantity
          Text(
            'Transfer Quantity',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('transfer_item_qty_field'),
            controller: qtyController,
            focusNode: qtyFocusNode,
            keyboardType: TextInputType.number,
            onChanged: (_) => onQtyChanged(),
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF0F172A),
            ),
            decoration: InputDecoration(
              hintText: 'Enter quantity',
              errorText: enteredQty > selectedVariant.availableAtSource
                  ? 'Only ${selectedVariant.availableAtSource} units are available at $fromLocation.'
                  : (enteredQty <= 0 && qtyController.text.trim().isNotEmpty
                        ? 'Quantity must be greater than zero.'
                        : null),
              errorStyle: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFDC2626),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF181513)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Remaining stock preview (Requirement 10)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                _buildStockPreviewRow(
                  'Available now',
                  '${selectedVariant.availableAtSource} units',
                ),
                const SizedBox(height: 6),
                _buildStockPreviewRow(
                  'Transfer',
                  '${isQtyValid ? enteredQty : 0} units',
                ),
                const Divider(height: 14, color: Color(0xFFE2E8F0)),
                _buildStockPreviewRow(
                  'Remaining at source',
                  '${isQtyValid ? remainingStock : selectedVariant.availableAtSource} units',
                  isBold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
