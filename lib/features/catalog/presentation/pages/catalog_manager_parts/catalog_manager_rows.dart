// ignore_for_file: deprecated_member_use, unused_element_parameter, use_build_context_synchronously
part of '../catalog_manager_page.dart';

extension _CatalogManagerRows on _CatalogManagerPageState {
  Widget _buildTableHeader({required List<String> columns}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          const SizedBox(width: 4),
          const Icon(
            Icons.folder_outlined,
            size: 16,
            color: Colors.transparent,
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Text(
              'Category',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
                letterSpacing: 0.3,
              ),
            ),
          ),
          for (final col in columns) _hdr(col),
        ],
      ),
    );
  }

  Widget _buildCategoryRow(_CategoryItem cat, {int depth = 0}) {
    final isSelected = _selectedCategory?.id == cat.id;

    return Column(
      children: [
        ThreadStockHoverRow(
          rowId: cat.id,
          isSelected: isSelected,
          showLeftAccent: true,
          onTap: () => _updateState(() => _selectedCategory = cat),
          child: Container(
            padding: EdgeInsets.only(
              left: 16.0 + depth * 20,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 4),
                const Icon(
                  Icons.folder_outlined,
                  size: 18,
                  color: Color(0xFFF59E0B),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Text(
                    cat.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Text(
                    _fmt(cat.products),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Text(
                    _fmt(cat.variants),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 85,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: cat.isActive
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: cat.isActive
                              ? const Color(0xFFBBF7D0)
                              : const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: Text(
                        cat.isActive ? 'Active' : 'Inactive',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: cat.isActive
                              ? const Color(0xFF059669)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 95,
                  child: Text(
                    cat.lastUpdated != null
                        ? _fmtDate(cat.lastUpdated)
                        : '—',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (action) {
                      if (action == 'edit') {
                        _showEditCategoryDialog(cat);
                      } else if (action == 'delete') {
                        _handleDeleteCategory(cat, cat.products);
                      } else if (action == 'select') {
                        _updateState(() => _selectedCategory = cat);
                      }
                    },
                    itemBuilder: (_) => [
                      _popupItem(
                        'Inspect Category',
                        Icons.visibility_outlined,
                        value: 'select',
                      ),
                      _popupItem('Edit', Icons.edit_outlined, value: 'edit'),
                      _popupItem(
                        'Delete',
                        Icons.delete_outline_rounded,
                        value: 'delete',
                        destructive: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBrandRow(Brand brand) {
    final isSelected = _selectedBrand?.id == brand.id;
    final productCount = _products.where((p) => p.brandId == brand.id).length;

    return Column(
      children: [
        ThreadStockHoverRow(
          isSelected: isSelected,
          onTap: () => _updateState(() => _selectedBrand = brand),
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.branding_watermark_outlined,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    brand.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmt(productCount),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmtDate(brand.createdAt),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (_) {},
                    itemBuilder: (_) => [
                      _popupItem('View Products', Icons.inventory_2_outlined),
                      _popupItem('Edit', Icons.edit_outlined),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCollectionRow(ProductCollection collection) {
    final isSelected = _selectedCollection?.id == collection.id;
    final productCount = _products
        .where((p) => p.collectionId == collection.id)
        .length;

    return Column(
      children: [
        ThreadStockHoverRow(
          isSelected: isSelected,
          onTap: () => _updateState(() => _selectedCollection = collection),
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.auto_awesome_motion_outlined,
                  size: 18,
                  color: Color(0xFF6366F1),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    collection.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    collection.season?.isNotEmpty == true
                        ? collection.season!
                        : '—',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _fmt(productCount),
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    onSelected: (val) {
                      if (val == 'Edit Collection') {
                        _showAddCollectionDialog(collection);
                      } else if (val == 'Delete') {
                        _showDeleteCollectionConfirmation(collection);
                      } else if (val == 'View Products') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Collection "${collection.name}" contains $productCount products',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      _popupItem('View Products', Icons.inventory_2_outlined),
                      _popupItem('Edit Collection', Icons.edit_outlined),
                      _popupItem(
                        'Delete',
                        Icons.delete_outline,
                        destructive: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAttributeRow(ProductAttributeDefinition attr) {
    return Column(
      children: [
        ThreadStockHoverRow(
          child: Container(
            padding: const EdgeInsets.only(
              left: 16.0,
              right: 16,
              top: 10,
              bottom: 10,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                const SizedBox(width: 8),
                const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: Color(0xFF0D9488),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Text(
                    attr.name,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      attr.dataType.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF4B5563),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    attr.appliesTo == 'variant' ? 'Variant' : 'Product',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF374151),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    attr.required ? 'Yes' : 'No',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: attr.required
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: attr.required
                          ? const Color(0xFFD97706)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Active',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF059669),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _inspectorMetricRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF4B5563),
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: valueColor ?? const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductPreviewTile(Product p) {
    final vCount = _productVariantCounts[p.id] ?? 0;
    final summary = _inventorySummaries[p.id];

    Color badgeBg = const Color(0xFFF3F4F6);
    Color badgeFg = const Color(0xFF4B5563);
    String statusText = '—';

    if (summary != null) {
      switch (summary.stockStatus) {
        case StockStatus.inStock:
          badgeBg = const Color(0xFFECFDF5);
          badgeFg = const Color(0xFF059669);
          statusText = 'In Stock';
          break;
        case StockStatus.lowStock:
          badgeBg = const Color(0xFFFFFBEB);
          badgeFg = const Color(0xFFD97706);
          statusText = 'Low Stock';
          break;
        case StockStatus.outOfStock:
          badgeBg = const Color(0xFFFEF2F2);
          badgeFg = const Color(0xFFDC2626);
          statusText = 'Out of Stock';
          break;
        case StockStatus.trackingDisabled:
          badgeBg = const Color(0xFFF3F4F6);
          badgeFg = const Color(0xFF6B7280);
          statusText = 'Untracked';
          break;
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 15,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1F2937),
                  ),
                ),
                Text(
                  '$vCount ${vCount == 1 ? 'variant' : 'variants'}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              statusText,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: badgeFg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9CA3AF),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iStatusRow(String label, bool active) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF9CA3AF),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: active ? const Color(0xFFECFDF5) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active
                    ? const Color(0xFFBBF7D0)
                    : const Color(0xFFE5E7EB),
              ),
            ),
            child: Text(
              active ? 'Active' : 'Inactive',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: active
                    ? const Color(0xFF059669)
                    : const Color(0xFF6B7280),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
