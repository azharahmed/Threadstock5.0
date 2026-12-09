// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../inventory_products_view.dart';

extension _InventoryProductsDialogs on _InventoryProductsViewState {
  void _showFiltersModal() {
    String tempCategory = _selectedCategory;
    String tempSupplier = _selectedSupplier;
    String tempStatus = _selectedStatus;
    String tempSeason = _selectedSeason;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFE5DACD)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFBF4EB),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.filter_list_rounded,
                                  size: 18,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Filter Products',
                                style: GoogleFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                tempCategory = 'All Categories';
                                tempSupplier = 'All Suppliers';
                                tempStatus = 'All Statuses';
                                tempSeason = 'All Seasons';
                              });
                              _clearFilters();
                            },
                            child: Text(
                              'Reset All',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF991B1B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _buildModalDropdown(
                        label: 'Category',
                        value: tempCategory,
                        items: _categories,
                        onChanged: (val) => setModalState(
                          () => tempCategory = val ?? 'All Categories',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Supplier',
                        value: tempSupplier,
                        items: _suppliers,
                        onChanged: (val) => setModalState(
                          () => tempSupplier = val ?? 'All Suppliers',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Stock Health Status',
                        value: tempStatus,
                        items: const [
                          'All Statuses',
                          'Healthy',
                          'Low Stock',
                          'Out of Stock',
                          'Draft',
                          'Archived',
                        ],
                        onChanged: (val) => setModalState(
                          () => tempStatus = val ?? 'All Statuses',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildModalDropdown(
                        label: 'Season',
                        value: tempSeason,
                        items: _seasons,
                        onChanged: (val) => setModalState(
                          () => tempSeason = val ?? 'All Seasons',
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4B5563),
                              side: const BorderSide(color: Color(0xFFD1D5DB)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                              _updateState(() {
                                _selectedCategory = tempCategory;
                                _selectedCategoryId =
                                    (tempCategory != 'All Categories')
                                    ? _loadedCategories
                                          .firstWhere(
                                            (c) => c.name == tempCategory,
                                            orElse: () => ProductCategory(
                                              id: 'all',
                                              name: '',
                                              businessId: '',
                                            ),
                                          )
                                          .id
                                    : 'all';
                                _selectedSupplier = tempSupplier;
                                _selectedSupplierId =
                                    (tempSupplier != 'All Suppliers')
                                    ? _loadedSuppliers
                                          .firstWhere(
                                            (s) => s.name == tempSupplier,
                                            orElse: () => Supplier(
                                              id: 'all',
                                              name: '',
                                              businessId: '',
                                            ),
                                          )
                                          .id
                                    : 'all';
                                _selectedStatus = tempStatus;
                                _selectedSeason = tempSeason;
                              });
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF181513),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                            ),
                            child: const Text('Apply Filters'),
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
    );
  }

  Widget _buildModalDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: items.contains(value) ? value : items.first,
          decoration: InputDecoration(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
          items: items
              .map(
                (i) => DropdownMenuItem(
                  value: i,
                  child: Text(i, style: GoogleFonts.inter(fontSize: 13)),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }

  void _showAiProductInsightsModal() {
    final totalUnits = _products.fold<int>(0, (sum, p) => sum + p.available);
    final totalSales30d = _products.fold<int>(0, (sum, p) => sum + p.sales30d);
    final publishedItems = _products.where((p) => !p.isDraft).toList();
    final lowStockItems = publishedItems
        .where((p) => p.statusType == InventoryProductStatusType.lowStock)
        .toList();
    final outOfStockItems = publishedItems
        .where((p) => p.statusType == InventoryProductStatusType.outOfStock)
        .toList();
    final sortedBySales = publishedItems.toList()
      ..sort((a, b) => b.sales30d.compareTo(a.sales30d));
    final fastMoving = sortedBySales.take(3).toList();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE5DACD)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 22,
                            color: Color(0xFFD97706),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'AI Inventory Intelligence',
                                style: GoogleFonts.inter(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Stock run-rate, velocity metrics & rebalancing insights',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          icon: const Icon(Icons.close, size: 20),
                          color: const Color(0xFF9CA3AF),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: 'Total Available',
                            value: '$totalUnits units',
                            subtitle: '${_products.length} SKU lines',
                            icon: Icons.inventory_2_outlined,
                            iconColor: const Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: '30-Day Velocity',
                            value: '$totalSales30d sold',
                            subtitle:
                                '${(totalSales30d / 30).toStringAsFixed(1)} units/day avg',
                            icon: Icons.trending_up_rounded,
                            iconColor: const Color(0xFF16A34A),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildInsightKpiCard(
                            label: 'Stock Health Alerts',
                            value:
                                '${lowStockItems.length + outOfStockItems.length} items',
                            subtitle:
                                '${lowStockItems.length} low · ${outOfStockItems.length} out',
                            icon: Icons.warning_amber_rounded,
                            iconColor: const Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Fast-Moving Stock & Run-Rate',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (fastMoving.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Text(
                          'No sales run-rate recorded yet. Insights update automatically as orders flow through POS or e-commerce channels.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      )
                    else
                      for (final prod in fastMoving) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(
                                  Icons.bolt_rounded,
                                  size: 18,
                                  color: Color(0xFFD97706),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      prod.name,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF92400E),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Run-rate: ${prod.sales30d} units / 30d (${(prod.sales30d / 30).toStringAsFixed(1)} units/day) · ${prod.available} on hand (~${prod.sales30d > 0 ? (prod.available / (prod.sales30d / 30)).toStringAsFixed(1) : '∞'} days supply)',
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.recommend_rounded,
                            size: 20,
                            color: Color(0xFF16A34A),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AI Rebalancing Recommendation',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF15803D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lowStockItems.isNotEmpty
                                      ? 'Recommend initiating an inbound stock transfer for ${lowStockItems.first.name} from an upstream facility to replenish safety margins before run-out.'
                                      : 'Inventory velocity is balanced across catalog lines. Runways are healthy at current turnover rates.',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: const Color(0xFF166534),
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FilledButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF181513),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                          ),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _generateInventoryReport() async {
    final selected = _products
        .where((p) => p.isSelected || _selectedProductIds.contains(p.id))
        .toList();
    final targetProducts = selected.isNotEmpty ? selected : _filteredProducts;

    if (targetProducts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No products available to export.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF991B1B),
        ),
      );
      return;
    }

    final StringBuffer csv = StringBuffer();
    csv.writeln(
      'Product Name,SKU,Category,Supplier,Available,Committed,Incoming,Sales 30D,Sell-Through %,Status,Location',
    );
    for (final p in targetProducts) {
      final cleanName = p.name.replaceAll('"', '""');
      final cleanSku = p.sku.replaceAll('"', '""');
      final cleanCat = (p.categoryName ?? '').replaceAll('"', '""');
      final cleanSup = (p.supplierName ?? '').replaceAll('"', '""');
      final loc = widget.locationId ?? 'Primary Facility';
      csv.writeln(
        '"$cleanName","$cleanSku","$cleanCat","$cleanSup",${p.available},${p.committed},${p.incoming},${p.sales30d},${p.sellThroughPct}%,"${p.status}","$loc"',
      );
    }

    final filename =
        'inventory_report_${DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first}.csv';
    final bytes = Uint8List.fromList(utf8.encode(csv.toString()));

    try {
      final xFile = XFile.fromData(bytes, name: filename, mimeType: 'text/csv');
      await Share.shareXFiles(
        [xFile],
        text: 'ThreadStock Inventory Export (${targetProducts.length} items)',
        subject: 'ThreadStock Inventory Report',
      );
    } catch (e) {
      debugPrint('Share CSV failed: $e');
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported inventory report with ${targetProducts.length} products.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF15803D),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _showBulkUpdateModal() async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Action requires "inventory.manage" permission.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF991B1B),
        ),
      );
      return;
    }

    final selected = _products.where((p) => p.isSelected).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Select at least one product using the table checkboxes to perform a bulk update.',
            style: GoogleFonts.inter(fontSize: 13),
          ),
          backgroundColor: const Color(0xFF181512),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    String? selectedCategoryName;
    int? lowStockThreshold;
    bool? trackStockLevels;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFE5DACD)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFBF4EB),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.edit_note_rounded,
                              size: 20,
                              color: Color(0xFFB45309),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Bulk Update Products',
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Updating ${selected.length} selected items',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: Color(0xFFB45309),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Physical inventory counts cannot be mutated directly through bulk updates. Use Adjust Stock or Transfers to modify physical quantities.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF92400E),
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Set Category',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: selectedCategoryName,
                        hint: Text(
                          'Keep existing category',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF9CA3AF),
                          ),
                        ),
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Keep existing category'),
                          ),
                          ..._categories
                              .where((c) => c != 'All Categories')
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              ),
                        ],
                        onChanged: (val) =>
                            setModalState(() => selectedCategoryName = val),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Low Stock Threshold',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: 'e.g. 10 (Leave empty to keep existing)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onChanged: (val) {
                          final parsed = int.tryParse(val.trim());
                          setModalState(() => lowStockThreshold = parsed);
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            'Enable Stock Tracking',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF374151),
                            ),
                          ),
                          const Spacer(),
                          DropdownButton<bool?>(
                            value: trackStockLevels,
                            underline: const SizedBox(),
                            items: const [
                              DropdownMenuItem(
                                value: null,
                                child: Text('Keep existing'),
                              ),
                              DropdownMenuItem(
                                value: true,
                                child: Text('Enabled'),
                              ),
                              DropdownMenuItem(
                                value: false,
                                child: Text('Disabled'),
                              ),
                            ],
                            onChanged: (val) =>
                                setModalState(() => trackStockLevels = val),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: isSaving
                                ? null
                                : () => Navigator.of(dialogContext).pop(),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: isSaving
                                ? null
                                : () async {
                                    final nav = Navigator.of(dialogContext);
                                    final messenger = ScaffoldMessenger.of(
                                      this.context,
                                    );
                                    setModalState(() => isSaving = true);
                                    final repo =
                                        widget.productRepository ??
                                        ProductRepository(
                                          client: Supabase.instance.client,
                                        );

                                    String? targetCatId;
                                    if (selectedCategoryName != null) {
                                      final match = _loadedCategories
                                          .where(
                                            (c) =>
                                                c.name == selectedCategoryName,
                                          )
                                          .firstOrNull;
                                      targetCatId = match?.id;
                                    }

                                    int failedCount = 0;
                                    for (final prodRow in selected) {
                                      try {
                                        final fullProd = await repo.getProduct(
                                          prodRow.id,
                                        );
                                        if (fullProd != null) {
                                          final updated = fullProd.copyWith(
                                            categoryId:
                                                targetCatId ??
                                                fullProd.categoryId,
                                            lowStockThreshold:
                                                lowStockThreshold ??
                                                fullProd.lowStockThreshold,
                                            trackStockLevels:
                                                trackStockLevels ??
                                                fullProd.trackStockLevels,
                                          );
                                          await repo.updateProduct(updated);
                                        }
                                      } catch (e) {
                                        failedCount++;
                                        debugPrint(
                                          'Failed to bulk update product ${prodRow.id}: $e',
                                        );
                                      }
                                    }

                                    nav.pop();
                                    if (mounted) {
                                      if (failedCount == 0) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Successfully updated ${selected.length} products.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFF15803D,
                                            ),
                                          ),
                                        );
                                      } else if (failedCount == selected.length) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Failed to update all ${selected.length} products.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFFDC2626,
                                            ),
                                          ),
                                        );
                                      } else {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Updated ${selected.length - failedCount} products; $failedCount updates failed.',
                                              style: GoogleFonts.inter(
                                                fontSize: 13,
                                              ),
                                            ),
                                            backgroundColor: const Color(
                                              0xFFB45309,
                                            ),
                                          ),
                                        );
                                      }
                                      _loadData();
                                    }
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF181513),
                              foregroundColor: Colors.white,
                            ),
                            child: isSaving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text('Apply Updates (${selected.length})'),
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
    );
  }

  Future<void> _openAddVariantDialog(InventoryProductRow product) async {
    final created = await showDialog<ProductVariant>(
      context: context,
      builder: (ctx) => AddProductVariantDialog(
        productId: product.id,
        productName: product.name,
        businessId: widget.businessId,
        productRepository: widget.productRepository,
        locationRepository: widget.locationRepository,
      ),
    );
    if (created != null) {
      await _loadData();
      if (mounted) {
        _updateState(() {
          _focusedProductId = product.id;
        });
      }
    }
  }

  Future<void> _confirmArchiveProduct(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Archive Product',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to archive "${product.name}"? It will be hidden from the active catalog. Existing stock and order history will be preserved.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Archive',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        await repo.archiveProduct(product.id, businessId: widget.businessId);
        if (_focusedProductId == product.id) {
          _focusedProductId = null;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Product "${product.name}" archived.'),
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
              content: Text('Failed to archive product: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _handlePublishDraft(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Publish Product',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Publish "${product.name}" to make it active in your catalog and inventory?',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Publish',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        final fullProd = await repo.getProduct(product.id);
        if (fullProd != null) {
          await repo.updateProduct(fullProd.copyWith(status: 'active'));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Product "${product.name}" published.'),
                backgroundColor: const Color(0xFF181513),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          await _loadData();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to publish product: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _confirmDeleteDraft(InventoryProductRow product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Delete Draft',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to delete draft "${product.name}"? This action cannot be undone.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: const Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final repo = widget.productRepository ?? ProductRepository();
        await repo.deleteProduct(product.id, businessId: widget.businessId);
        if (_focusedProductId == product.id) {
          _focusedProductId = null;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Draft "${product.name}" deleted.'),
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
              content: Text('Failed to delete draft: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }
}
