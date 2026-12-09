// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../inventory_products_view.dart';

extension _InventoryProductsTable on _InventoryProductsViewState {
  Widget _buildTableHeaderText({
    required String text,
    String? tooltip,
    bool isCenter = false,
    InventorySortColumn? sortColumn,
  }) {
    final isCurrentSort = sortColumn != null && _sortColumn == sortColumn;
    final textWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: isCenter ? Alignment.center : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: isCenter
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          Text(
            text,
            textAlign: isCenter ? TextAlign.center : TextAlign.start,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: isCurrentSort ? FontWeight.w700 : FontWeight.w600,
              color: isCurrentSort
                  ? const Color(0xFFB45309)
                  : const Color(0xFF6B7280),
            ),
          ),
          if (sortColumn != null) ...[
            const SizedBox(width: 3),
            Icon(
              isCurrentSort
                  ? (_sortAscending
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded)
                  : Icons.unfold_more_rounded,
              size: 13,
              color: isCurrentSort
                  ? const Color(0xFFB45309)
                  : const Color(0xFF9CA3AF),
            ),
          ],
        ],
      ),
    );

    Widget headerItem = textWidget;
    if (tooltip != null && tooltip.isNotEmpty) {
      TooltipAccent accent = TooltipAccent.neutral;
      IconData tipIcon = Icons.info_outline_rounded;
      if (text.contains('Available')) {
        accent = TooltipAccent.healthy;
        tipIcon = Icons.inventory_2_outlined;
      } else if (text.contains('Committed')) {
        accent = TooltipAccent.warning;
        tipIcon = Icons.lock_outline_rounded;
      } else if (text.contains('Incoming')) {
        accent = TooltipAccent.purchasing;
        tipIcon = Icons.move_to_inbox_rounded;
      } else if (text.contains('Sales 30D')) {
        accent = TooltipAccent.sales;
        tipIcon = Icons.analytics_outlined;
      } else if (text.contains('Sell-through')) {
        accent = TooltipAccent.sales;
        tipIcon = Icons.percent_rounded;
      } else if (text.contains('Variants')) {
        accent = TooltipAccent.inventory;
        tipIcon = Icons.style_outlined;
      } else if (text.contains('Status')) {
        accent = TooltipAccent.neutral;
        tipIcon = Icons.info_outline_rounded;
      }

      headerItem = ThreadStockTooltip(
        title: text,
        description: tooltip,
        icon: tipIcon,
        accent: accent,
        child: textWidget,
      );
    }

    if (sortColumn != null) {
      return InkWell(
        onTap: () => _toggleSort(sortColumn),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: headerItem,
        ),
      );
    }

    return headerItem;
  }

  void _handleBulkRestock() {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    if (selected.length == 1) {
      _handleReplenish(selected.first);
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.add_shopping_cart_rounded,
              color: Color(0xFFD97706),
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Restock ${selected.length} Products',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16,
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
              Text(
                'A purchase order draft will be created with prefilled details for the selected products:',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF4B5563),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: selected.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 10),
                  itemBuilder: (context, index) {
                    final p = selected[index];
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${p.sku} • ${p.available} units available',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _handleReplenish(selected.first);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Purchase order prefilled with ${selected.first.name} (${selected.length} items queued for restock).',
                  ),
                  backgroundColor: const Color(0xFFD97706),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Proceed to Restock',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _handleBulkAdjustStock() {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    if (widget.onAdjustStock != null) {
      widget.onAdjustStock!();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stock adjustment opened for ${selected.length} selected products.',
          ),
          backgroundColor: const Color(0xFF181513),
        ),
      );
    } else if (widget.onAdjustProductStock != null) {
      widget.onAdjustProductStock!(selected.first.id);
    }
  }

  Future<void> _handleBulkChangeStatus() async {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;
    String newStatus = 'active';

    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Change Status (${selected.length} Products)',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Select the inventory status to apply to all ${selected.length} selected products:',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF4B5563),
                  ),
                ),
                const SizedBox(height: 14),
                ...[
                  (
                    'active',
                    'Active',
                    'Visible and available for orders & sales',
                  ),
                  (
                    'draft',
                    'Draft',
                    'Hidden from active catalog channels while editing',
                  ),
                  (
                    'archived',
                    'Archived',
                    'Deactivated and removed from active operations',
                  ),
                ].map((opt) {
                  final isChecked = newStatus == opt.$1;
                  return InkWell(
                    onTap: () => setDialogState(() => newStatus = opt.$1),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isChecked
                            ? const Color(0xFFFAF7F0)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isChecked
                              ? const Color(0xFFB48228)
                              : const Color(0xFFE5E7EB),
                          width: isChecked ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isChecked
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: isChecked
                                ? const Color(0xFFB48228)
                                : const Color(0xFF9CA3AF),
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.$2,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                                Text(
                                  opt.$3,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(newStatus),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                'Apply Status Change',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed != null && mounted) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        for (final p in selected) {
          await repo.updateProductStatus(
            p.id,
            confirmed,
            businessId: widget.businessId,
          );
        }
        _clearSelection();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Successfully updated ${selected.length} products to "$confirmed".',
              ),
              backgroundColor: const Color(0xFF15803D),
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to update product statuses: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  Future<void> _handleBulkDelete() async {
    final selected = _selectedProducts;
    if (selected.isEmpty) return;

    final totalVariants = selected.fold<int>(
      0,
      (sum, p) => sum + p.variantsCount,
    );
    final totalStock = selected.fold<int>(0, (sum, p) => sum + p.available);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFDC2626),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Delete ${selected.length} selected ${selected.length == 1 ? "product" : "products"}?',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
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
              Text(
                'You are about to permanently delete ${selected.length} ${selected.length == 1 ? "product" : "products"} from your catalog.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Impact Summary',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF991B1B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '• $totalVariants total variants affected\n'
                            '• $totalStock total units of stock in inventory\n'
                            '• Linked stock history & draft records will be permanently removed.',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFFB91C1C),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
              backgroundColor: const Color(0xFFFEF2F2),
              side: const BorderSide(color: Color(0xFFFECACA)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Delete Products',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        for (final p in selected) {
          await repo.deleteProduct(p.id, businessId: widget.businessId);
        }
        _clearSelection();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Successfully deleted ${selected.length} products.',
              ),
              backgroundColor: const Color(0xFF181513),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to delete products: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  Widget _buildBulkActionBar() {
    return Container(
      key: const ValueKey('bulk_product_action_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5D8BE), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF181513).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 680;
          final isMedium = constraints.maxWidth < 860;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3EAD7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Color(0xFFB48228),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$_selectedCount ${_selectedCount == 1 ? 'product' : 'products'} selected',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 3,
                        height: 3,
                        decoration: const BoxDecoration(
                          color: Color(0xFF94A3B8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('clear_selection_btn'),
                        onTap: _clearSelection,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            'Clear selection',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF92400E),
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Primary operational: Restock
                      _buildCompactActionButton(
                        key: const ValueKey('bulk_action_restock'),
                        icon: Icons.inventory_2_outlined,
                        label: 'Restock',
                        isOperational: true,
                        onTap: _handleBulkRestock,
                      ),
                      const SizedBox(width: 6),

                      // Primary operational: Adjust Stock
                      _buildCompactActionButton(
                        key: const ValueKey('bulk_action_adjust'),
                        icon: Icons.tune_rounded,
                        label: 'Adjust Stock',
                        isOperational: true,
                        onTap: _handleBulkAdjustStock,
                      ),
                      const SizedBox(width: 6),

                      if (!isNarrow && !isMedium) ...[
                        _buildCompactActionButton(
                          key: const ValueKey('bulk_action_export'),
                          icon: Icons.download_rounded,
                          label: 'Export',
                          onTap: _generateInventoryReport,
                        ),
                        const SizedBox(width: 6),
                      ],

                      PopupMenuButton<String>(
                        tooltip: 'More actions',
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        onSelected: (val) {
                          switch (val) {
                            case 'status':
                              _handleBulkChangeStatus();
                              break;
                            case 'export':
                              _generateInventoryReport();
                              break;
                            case 'delete':
                              _handleBulkDelete();
                              break;
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'status',
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 16,
                                  color: Color(0xFF4B5563),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Change Status',
                                  style: GoogleFonts.inter(fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          if (isNarrow || isMedium)
                            PopupMenuItem(
                              value: 'export',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.download_rounded,
                                    size: 16,
                                    color: Color(0xFF4B5563),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Export',
                                    style: GoogleFonts.inter(fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                          if (isNarrow)
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: Color(0xFFDC2626),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Delete',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFD6CEBA)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'More',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF374151),
                                ),
                              ),
                              const Icon(
                                Icons.arrow_drop_down,
                                size: 16,
                                color: Color(0xFF374151),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (!isNarrow) ...[
                        const SizedBox(width: 6),
                        _buildCompactActionButton(
                          key: const ValueKey('bulk_action_delete'),
                          icon: Icons.delete_outline_rounded,
                          label: 'Delete',
                          isDestructive: true,
                          onTap: _handleBulkDelete,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCompactActionButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isOperational = false,
    bool isDestructive = false,
  }) {
    Color borderColor;
    Color bgColor;
    Color fgColor;

    if (isDestructive) {
      borderColor = const Color(0xFFFECACA);
      bgColor = const Color(0xFFFEF2F2);
      fgColor = const Color(0xFFDC2626);
    } else if (isOperational) {
      borderColor = const Color(0xFFFDE68A);
      bgColor = const Color(0xFFFFFBEB);
      fgColor = const Color(0xFF92400E);
    } else {
      borderColor = const Color(0xFFD6CEBA);
      bgColor = Colors.white;
      fgColor = const Color(0xFF1E293B);
    }

    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fgColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Product Table Card
  Widget _buildProductsTableCard() {
    final sorted = _sortedProducts;
    final totalPages = sorted.isEmpty
        ? 1
        : ((sorted.length + _InventoryProductsViewState._pageSize - 1) ~/ _InventoryProductsViewState._pageSize);
    final safePage = _currentPage.clamp(0, totalPages - 1);
    final startIdx = sorted.isEmpty ? 0 : safePage * _InventoryProductsViewState._pageSize;
    final endIdx = sorted.isEmpty
        ? 0
        : (startIdx + _InventoryProductsViewState._pageSize).clamp(0, sorted.length);
    final pageItems = sorted.isEmpty
        ? const <InventoryProductRow>[]
        : sorted.sublist(startIdx, endIdx);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          // Table Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _toggleSelectAll,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 20,
                    child: Icon(
                      _allVisibleSelected
                          ? Icons.check_box_rounded
                          : (_anyVisibleSelected
                                ? Icons.indeterminate_check_box_rounded
                                : Icons.check_box_outline_blank),
                      size: 18,
                      color: _anyVisibleSelected
                          ? const Color(0xFF181513)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 32,
                  child: _buildTableHeaderText(
                    text: 'Product',
                    sortColumn: InventorySortColumn.product,
                  ),
                ),
                Expanded(
                  flex: 14,
                  child: _buildTableHeaderText(
                    text: 'Variants',
                    sortColumn: InventorySortColumn.variants,
                    tooltip:
                        'Number of product variants such as size, color, or material.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Available',
                    sortColumn: InventorySortColumn.available,
                    tooltip:
                        'Sellable units currently available at the selected location(s).',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Incoming',
                    sortColumn: InventorySortColumn.incoming,
                    tooltip:
                        'Units expected from open purchase orders or inbound transfers.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Sales 30D',
                    sortColumn: InventorySortColumn.sales30d,
                    tooltip: 'Units sold during the last 30 days.',
                  ),
                ),
                Expanded(
                  flex: 13,
                  child: _buildTableHeaderText(
                    text: 'Sell-through %',
                    sortColumn: InventorySortColumn.sellThrough,
                    tooltip:
                        'Percentage of available inventory sold during the measured period.',
                  ),
                ),
                Expanded(
                  flex: 16,
                  child: Center(
                    child: _buildTableHeaderText(
                      text: 'Status',
                      isCenter: true,
                      sortColumn: InventorySortColumn.status,
                      tooltip:
                          'Inventory status based on stock tracking, available quantity, and low-stock threshold.',
                    ),
                  ),
                ),
                const SizedBox(width: 24),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Rows
          if (sorted.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 36,
                      color: Color(0xFF94A3B8),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _products.isEmpty
                          ? 'No products found'
                          : 'No matching products',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _products.isEmpty
                          ? 'Products added to your catalog will appear here.'
                          : 'Try adjusting your filters to find what you are looking for.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    if (_products.isEmpty &&
                        widget.onAddProduct != null &&
                        AuthorizationService.instance.can('inventory.manage')) ...[
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        key: const ValueKey('empty_catalog_add_product_btn'),
                        onPressed: widget.onAddProduct,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Add Product'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                    if (_products.isNotEmpty && _activeFiltersCount > 0) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const ValueKey('empty_search_clear_filters_btn'),
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.close_rounded, size: 14),
                        label: const Text('Clear Filters'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF991B1B),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                          backgroundColor: const Color(0xFFFEF2F2),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else ...[
            for (int i = 0; i < pageItems.length; i++) ...[
              _buildTableRow(startIdx + i, pageItems[i]),
              const Divider(height: 1, color: Color(0xFFF7F5F0)),
            ],
          ],

          // Table Pagination Footer
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  sorted.isEmpty
                      ? 'Showing 0 of 0 products'
                      : 'Showing ${startIdx + 1}–$endIdx of ${sorted.length} products',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                Row(
                  children: [
                    InkWell(
                      onTap: safePage > 0
                          ? () => _updateState(() => _currentPage = safePage - 1)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 15,
                          color: safePage > 0
                              ? const Color(0xFF1E293B)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      constraints: const BoxConstraints(minWidth: 24),
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFD97706)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${safePage + 1} / $totalPages',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: safePage + 1 < totalPages
                          ? () => _updateState(() => _currentPage = safePage + 1)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: safePage + 1 < totalPages
                              ? const Color(0xFF1E293B)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableRow(int index, InventoryProductRow item) {
    final isBulkSelected = _selectedProductIds.contains(item.id);
    final isCheckboxSelected = isBulkSelected;
    final isFocused = item.id == _focusedProductId;

    Color rowBackground;
    Border rowBorder;

    if (isBulkSelected && isFocused) {
      // Focused + bulk selected: same selected tint + stronger left accent
      rowBackground = const Color(0xFFF6F0E6);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        bottom: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        left: BorderSide(color: Color(0xFFB48228), width: 3.5),
        right: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
      );
    } else if (isBulkSelected) {
      // Bulk selected: 8–10% warm tint + checked checkbox
      rowBackground = const Color(0xFFF6F0E6);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        bottom: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
        left: BorderSide(color: Color(0xFFB48228), width: 2.0),
        right: BorderSide(color: Color(0xFFE5D8BE), width: 1.0),
      );
    } else if (isFocused) {
      // Focused: 3–5% warm tint + small left accent (weaker than checkbox selection)
      // very light warm ivory background, 2px warm/gold left accent, thin warm border
      rowBackground = const Color(0xFFFAF7F2);
      rowBorder = const Border(
        top: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
        bottom: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
        left: BorderSide(color: Color(0xFFD4A359), width: 2.0),
        right: BorderSide(color: Color(0xFFF0EAE1), width: 1.0),
      );
    } else {
      // Normal: white/ivory, no hover tint
      rowBackground = Colors.white;
      rowBorder = const Border(
        bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1.0),
        left: BorderSide(color: Colors.transparent, width: 2.0),
      );
    }

    return Semantics(
      selected: isBulkSelected,
      label:
          '${item.name}, ${isBulkSelected ? "selected" : (isFocused ? "focused" : "not selected")}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _selectProductForViewing(item.id);
        },
        child: Container(
          decoration: BoxDecoration(color: rowBackground, border: rowBorder),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              FocusableActionDetector(
                shortcuts: {
                  SingleActivator(LogicalKeyboardKey.space):
                      const ActivateIntent(),
                },
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) => _toggleProductCheckbox(item.id),
                  ),
                },
                child: Semantics(
                  checked: isCheckboxSelected,
                  label: 'Select ${item.name}',
                  child: Tooltip(
                    message: isCheckboxSelected
                        ? 'Unselect product'
                        : 'Select product',
                    child: InkWell(
                      onTap: () {
                        _toggleProductCheckbox(item.id);
                      },
                      borderRadius: BorderRadius.circular(4),
                      focusColor: const Color(
                        0xFFE5D8BE,
                      ).withValues(alpha: 0.5),
                      child: Padding(
                        padding: const EdgeInsets.all(2.0),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: Icon(
                            isCheckboxSelected
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank,
                            size: 18,
                            color: isCheckboxSelected
                                ? const Color(0xFF181513)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Product image + name + sku
              Expanded(
                flex: 32,
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SafeImage(
                        source: item.imagePath,
                        width: 34,
                        height: 34,
                        fit: BoxFit.cover,
                        borderRadius: BorderRadius.circular(6),
                        fallback: Container(
                          width: 34,
                          height: 34,
                          color: const Color(0xFFF1F5F9),
                          child: const Icon(
                            Icons.checkroom_rounded,
                            size: 16,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            item.sku,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Variants
              Expanded(
                flex: 14,
                child: Text(
                  '${item.variantsCount} variant${item.variantsCount == 1 ? '' : 's'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),

              // Available
              Expanded(
                flex: 13,
                child: Text(
                  '${item.available}',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
              ),

              // Incoming
              Expanded(
                flex: 13,
                child: Text(
                  '${item.incoming}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Sales 30D
              Expanded(
                flex: 13,
                child: Text(
                  '${item.sales30d}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Sell-through %
              Expanded(
                flex: 13,
                child: Text(
                  '${item.sellThroughPct}%',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),

              // Status Badge
              Expanded(
                flex: 16,
                child: Center(
                  child: item.isDraft
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStatusBadge(item.status, item.statusType),
                              const SizedBox(width: 4),
                              MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: () {
                                    if (widget.onEditProduct != null) {
                                      widget.onEditProduct!(item.id);
                                    } else {
                                      widget.onViewProductDetails?.call(
                                        item.id,
                                      );
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFD6CEBA),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.edit_outlined,
                                          size: 11,
                                          color: Color(0xFF574E45),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Edit',
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF574E45),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _buildStatusBadge(item.status, item.statusType),
                ),
              ),

              // Actions Three-Dot Menu
              PopupMenuButton<String>(
                tooltip: 'Product actions',
                splashRadius: 16,
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onSelected: (value) async {
                  switch (value) {
                    case 'view_details':
                      widget.onViewProductDetails?.call(item.id);
                      break;
                    case 'edit_product':
                      if (widget.onEditProduct != null) {
                        widget.onEditProduct!(item.id);
                      } else {
                        widget.onViewProductDetails?.call(item.id);
                      }
                      break;
                    case 'publish_product':
                      await _handlePublishDraft(item);
                      break;
                    case 'delete_draft':
                      await _confirmDeleteDraft(item);
                      break;
                    case 'add_variant':
                      await _openAddVariantDialog(item);
                      break;
                    case 'adjust_stock':
                      if (widget.onAdjustProductStock != null) {
                        widget.onAdjustProductStock!(item.id);
                      } else if (widget.onAdjustStock != null) {
                        widget.onAdjustStock!();
                      }
                      break;
                    case 'toggle_tracking':
                      await _toggleProductTracking(item);
                      break;
                    case 'stock_history':
                      if (widget.onProductStockHistory != null) {
                        widget.onProductStockHistory!(item.id);
                      } else if (widget.onStockHistory != null) {
                        widget.onStockHistory!();
                      }
                      break;
                    case 'archive_product':
                      await _confirmArchiveProduct(item);
                      break;
                  }
                },
                itemBuilder: (context) {
                  // If authorization is currently loading, show a loading item rather than a disabled menu
                  if (AuthorizationService.instance.isLoading) {
                    return <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        enabled: false,
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFB45309),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Checking permissions...',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ];
                  }

                  final canView = AuthorizationService.instance.can(
                    'inventory.view',
                  );
                  final canManage = AuthorizationService.instance.can(
                    'inventory.manage',
                  );
                  final canAdjust = AuthorizationService.instance.can(
                    'inventory.adjust',
                  );
                  final isTrackingDisabled =
                      item.statusType ==
                      InventoryProductStatusType.trackingDisabled;

                  if (item.isDraft) {
                    return <PopupMenuEntry<String>>[
                      if (canManage)
                        PopupMenuItem(
                          value: 'edit_product',
                          child: _buildMenuItem(
                            Icons.edit_outlined,
                            'Edit Product',
                            true,
                          ),
                        ),
                      if (canManage)
                        PopupMenuItem(
                          value: 'publish_product',
                          child: _buildMenuItem(
                            Icons.cloud_upload_outlined,
                            'Publish Product',
                            true,
                          ),
                        ),
                      if (canManage) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete_draft',
                          child: _buildMenuItem(
                            Icons.delete_outline_rounded,
                            'Delete Draft',
                            true,
                            isDestructive: true,
                          ),
                        ),
                      ],
                    ];
                  }

                  return <PopupMenuEntry<String>>[
                    PopupMenuItem(
                      value: 'view_details',
                      enabled: canView,
                      child: _buildMenuItem(
                        Icons.visibility_outlined,
                        'View Details',
                        canView,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'edit_product',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.edit_outlined,
                        'Edit Product',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'add_variant',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.add_circle_outline_rounded,
                        'Add Variant',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'adjust_stock',
                      enabled: canAdjust,
                      child: _buildMenuItem(
                        Icons.tune_rounded,
                        'Adjust Stock',
                        canAdjust,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle_tracking',
                      enabled: canManage,
                      child: _buildMenuItem(
                        isTrackingDisabled
                            ? Icons.sensors_outlined
                            : Icons.sensors_off_outlined,
                        isTrackingDisabled
                            ? 'Enable Tracking'
                            : 'Disable Tracking',
                        canManage,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'stock_history',
                      enabled: canView,
                      child: _buildMenuItem(
                        Icons.history_rounded,
                        'Stock History',
                        canView,
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'archive_product',
                      enabled: canManage,
                      child: _buildMenuItem(
                        Icons.archive_outlined,
                        'Archive Product',
                        canManage,
                        isDestructive: true,
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String text, InventoryProductStatusType type) {
    if (type == InventoryProductStatusType.draft) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFFF3EFEA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2DDD5)),
        ),
        child: Text(
          'Draft',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF574E45),
          ),
        ),
      );
    }
    Color bg;
    Color fg;
    String label = text;
    if (type == InventoryProductStatusType.trackingDisabled) {
      label = 'Tracking Disabled';
      bg = const Color(0xFFF1F5F9);
      fg = const Color(0xFF64748B);
    } else if (type == InventoryProductStatusType.healthy) {
      label = text == 'Draft' ? 'Draft' : 'In Stock';
      bg = const Color(0xFFDCFCE7);
      fg = const Color(0xFF15803D);
    } else if (type == InventoryProductStatusType.lowStock) {
      label = 'Low Stock';
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFD97706);
    } else if (type == InventoryProductStatusType.outOfStock) {
      label = 'Out of Stock';
      bg = const Color(0xFFFEE2E2);
      fg = const Color(0xFFDC2626);
    } else {
      bg = const Color(0xFFF1F5F9);
      fg = const Color(0xFF64748B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
