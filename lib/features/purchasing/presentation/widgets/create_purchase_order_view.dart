import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/supplier_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../../inventory/domain/models/supplier.dart';
import '../../data/purchasing_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'create_po_parts/create_po_models.dart';
part 'create_po_parts/create_po_widgets.dart';
part 'create_po_parts/create_po_dialogs_and_submit.dart';
part 'create_po_parts/create_po_header_and_search.dart';
part 'create_po_parts/create_po_lines_and_summary.dart';

enum POItemPickerTab { supplierProducts, allCatalog }


class CreatePurchaseOrderView extends StatefulWidget {
  const CreatePurchaseOrderView({
    super.key,
    this.onCreateOrder,
    this.onSaveDraft,
    this.initialSupplierId,
    this.initialSupplierName,
    this.initialProductId,
    this.initialProductName,
    this.initialVariantId,
    this.initialVariantName,
    this.initialSku,
    this.initialLocationId,
    this.initialCostPrice,
    this.initialAvailable,
  });

  final VoidCallback? onCreateOrder;
  final VoidCallback? onSaveDraft;
  final String? initialSupplierId;
  final String? initialSupplierName;
  final String? initialProductId;
  final String? initialProductName;
  final String? initialVariantId;
  final String? initialVariantName;
  final String? initialSku;
  final String? initialLocationId;
  final int? initialCostPrice;
  final int? initialAvailable;

  @override
  State<CreatePurchaseOrderView> createState() =>
      _CreatePurchaseOrderViewState();
}

class _CreatePurchaseOrderViewState extends State<CreatePurchaseOrderView> {
  void _updateState(VoidCallback fn) => setState(fn);
  String? _selectedSupplier;
  String? _selectedShipTo;
  String _selectedDate = '28 Feb 2027';
  final TextEditingController _referenceController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  bool _selectAll = false;
  bool _aiRecommendationApplied = false;
  bool _isSubmitting = false;

  List<Supplier> _suppliers = [];
  List<StockLocation> _locations = [];

  final List<String> _supplierOptions = [];
  final List<String> _warehouseOptions = [];
  bool _isLoadingDropdowns = true;
  String? _dropdownError;

  late final List<_POLineItem> _lineItems;

  List<PurchasableVariant> _catalogVariants = [];
  bool _isLoadingVariants = false;
  String? _catalogError;

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onBusinessChanged);
    _lineItems = [];
    if (widget.initialProductName != null || widget.initialProductId != null) {
      _lineItems.add(
        _POLineItem(
          name: widget.initialProductName ?? 'Product',
          sku: widget.initialSku ?? 'SKU',
          variant:
              widget.initialVariantName ?? (widget.initialSku ?? 'Standard'),
          available: widget.initialAvailable ?? 0,
          incoming: 0,
          aiRec: 20,
          qtyOrder: 20,
          unitCost: widget.initialCostPrice ?? 0,
          imageAsset: 'Assets/Images/no_image.png',
          productId: widget.initialProductId,
          variantId: widget.initialVariantId,
        ),
      );
    }
    _loadDropdownData();
  }


  void _showAddItemsDialog() {
    final searchCtrl = TextEditingController();
    String searchQuery = '';
    POItemPickerTab activeTab = POItemPickerTab.supplierProducts;
    final selectedIds = <String>{};
    bool linkToSupplier = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final selectedSupp = _suppliers
              .where((s) => s.name == _selectedSupplier)
              .firstOrNull;
          final selectedSuppId = selectedSupp?.id;

          final supplierVariants = _catalogVariants.where((v) {
            final matchesId =
                selectedSuppId != null && v.supplierId == selectedSuppId;
            final matchesName =
                v.supplierName != null && v.supplierName == _selectedSupplier;
            return matchesId || matchesName;
          }).toList();
          final allVariants = _catalogVariants;

          final currentList = activeTab == POItemPickerTab.supplierProducts
              ? supplierVariants
              : allVariants;

          final visibleItems = currentList.where((v) {
            if (searchQuery.isEmpty) return true;
            final q = searchQuery.toLowerCase();
            return v.productName.toLowerCase().contains(q) ||
                v.sku.toLowerCase().contains(q) ||
                (v.barcode != null && v.barcode!.toLowerCase().contains(q)) ||
                (v.color != null && v.color!.toLowerCase().contains(q)) ||
                (v.size != null && v.size!.toLowerCase().contains(q)) ||
                (v.material != null && v.material!.toLowerCase().contains(q)) ||
                v.variantDisplay.toLowerCase().contains(q);
          }).toList();

          final allVisibleSelected =
              visibleItems.isNotEmpty &&
              visibleItems.every((v) => selectedIds.contains(v.variantId));

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.add_shopping_cart_rounded,
                    color: Color(0xFFB45309),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Add Items to Purchase Order',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Supplier: $_selectedSupplier • Destination: $_selectedShipTo',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  color: const Color(0xFF94A3B8),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              height: 480,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  // Search Bar
                  TextField(
                    controller: searchCtrl,
                    onChanged: (val) {
                      setDialogState(() {
                        searchQuery = val.trim();
                      });
                    },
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
                      suffixIcon: searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              color: const Color(0xFF94A3B8),
                              onPressed: () {
                                setDialogState(() {
                                  searchCtrl.clear();
                                  searchQuery = '';
                                });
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
                  const SizedBox(height: 12),

                  // Mode Toggle: Supplier Products vs All Catalog
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                activeTab = POItemPickerTab.supplierProducts;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color:
                                    activeTab ==
                                        POItemPickerTab.supplierProducts
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                boxShadow:
                                    activeTab ==
                                        POItemPickerTab.supplierProducts
                                    ? [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.05,
                                          ),
                                          blurRadius: 4,
                                        ),
                                      ]
                                    : null,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Supplier Products (${supplierVariants.length})',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight:
                                      activeTab ==
                                          POItemPickerTab.supplierProducts
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color:
                                      activeTab ==
                                          POItemPickerTab.supplierProducts
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                activeTab = POItemPickerTab.allCatalog;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: activeTab == POItemPickerTab.allCatalog
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                boxShadow:
                                    activeTab == POItemPickerTab.allCatalog
                                    ? [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.05,
                                          ),
                                          blurRadius: 4,
                                        ),
                                      ]
                                    : null,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'All Catalog (${allVariants.length})',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight:
                                      activeTab == POItemPickerTab.allCatalog
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: activeTab == POItemPickerTab.allCatalog
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Header Bar for items
                  if (visibleItems.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 28,
                            child: Checkbox(
                              value: allVisibleSelected,
                              activeColor: const Color(0xFF181513),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: (val) {
                                setDialogState(() {
                                  if (val == true) {
                                    for (final item in visibleItems) {
                                      selectedIds.add(item.variantId);
                                    }
                                  } else {
                                    for (final item in visibleItems) {
                                      selectedIds.remove(item.variantId);
                                    }
                                  }
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Select All (${visibleItems.length})',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${selectedIds.length} selected',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Main List or Empty State
                  Expanded(
                    child: _buildDialogContent(
                      activeTab: activeTab,
                      searchQuery: searchQuery,
                      supplierVariants: supplierVariants,
                      allVariants: allVariants,
                      visibleItems: visibleItems,
                      selectedIds: selectedIds,
                      onSetDialogState: setDialogState,
                      onAddSingle: (v) {
                        _addVariantToLines(v);
                        Navigator.pop(ctx);
                      },
                      onSwitchToAllCatalog: () {
                        setDialogState(() {
                          activeTab = POItemPickerTab.allCatalog;
                        });
                      },
                    ),
                  ),

                  // Optional Supplier Linking Checkbox
                  if (activeTab == POItemPickerTab.allCatalog &&
                      selectedSuppId != null &&
                      selectedIds.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: linkToSupplier,
                              activeColor: const Color(0xFF181513),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: (val) {
                                setDialogState(() {
                                  linkToSupplier = val ?? false;
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Link selected products to $_selectedSupplier for future orders',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () async {
                        final selectedVariants = _catalogVariants
                            .where((v) => selectedIds.contains(v.variantId))
                            .toList();

                        for (final v in selectedVariants) {
                          _addVariantToLines(v);
                        }

                        if (linkToSupplier && selectedSuppId != null) {
                          final distinctProdIds = selectedVariants
                              .map((v) => v.productId)
                              .toSet();
                          for (final pid in distinctProdIds) {
                            unawaited(PurchasingRepository.instance.linkProductToSupplier(
                              productId: pid,
                              supplierId: selectedSuppId,
                            ));
                          }
                        }

                        Navigator.pop(ctx);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE2E8F0),
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  selectedIds.isEmpty
                      ? 'Add Selected'
                      : 'Add Selected (${selectedIds.length})',
                ),
              ),
            ],
          );
        },
      ),
    );
  }


  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onBusinessChanged);
    _referenceController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  int get _totalQty => _lineItems.fold(0, (sum, i) => sum + i.qtyOrder);
  int get _subtotal => _lineItems.fold(0, (sum, i) => sum + i.totalCost);
  int get _freight => _lineItems.isEmpty ? 0 : 4500;
  int get _customs => _lineItems.isEmpty ? 0 : 9408;
  int get _estimatedTotal =>
      _lineItems.isEmpty ? 0 : (_subtotal + _freight + _customs);


  void _showQtyEditor(_POLineItem item) {
    final controller = TextEditingController(text: '${item.qtyOrder}');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Edit Order Quantity',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.name} (${item.variant})',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'AI Recommended: ${item.aiRec} units',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Qty to Order',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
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
            onPressed: () {
              final v = int.tryParse(controller.text);
              if (v != null && v >= 0) {
                setState(() => item.qtyOrder = v);
                Navigator.of(ctx).pop();
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 980;
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _buildHeaderFields(),
                          const SizedBox(height: 16),
                          _buildAIBanner(),
                          const SizedBox(height: 16),
                          _buildSearchBar(),
                          const SizedBox(height: 16),
                          _buildLineItemsTable(),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    SizedBox(width: 340, child: _buildSummaryPanel()),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderFields(),
                  const SizedBox(height: 16),
                  _buildAIBanner(),
                  const SizedBox(height: 16),
                  _buildSearchBar(),
                  const SizedBox(height: 16),
                  _buildLineItemsTable(),
                  const SizedBox(height: 24),
                  _buildSummaryPanel(),
                  const SizedBox(height: 32),
                ],
              );
            },
          ),
        ],
      ),
    );
  }


  void _showScanItemDialog() {
    final barcodeController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.qr_code_scanner_rounded,
              color: Color(0xFFB45309),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Scan Barcode / SKU',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Scan a barcode using hardware scanner or enter SKU to add line item:',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: barcodeController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Barcode or SKU',
                hintText: 'e.g. TH-OX-WHT-M',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (val) {
                if (val.trim().isNotEmpty) {
                  _addScannedItem(val.trim());
                  Navigator.pop(ctx);
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (barcodeController.text.trim().isNotEmpty) {
                _addScannedItem(barcodeController.text.trim());
                Navigator.pop(ctx);
              }
            },
            child: const Text('Add Item'),
          ),
        ],
      ),
    );
  }


  bool get _canSubmitOrder =>
      !_isSubmitting &&
      _lineItems.isNotEmpty &&
      _suppliers.isNotEmpty &&
      _selectedSupplier != null &&
      _locations.isNotEmpty &&
      _selectedShipTo != null &&
      _dropdownError == null;

}


