import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/supplier_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../../inventory/domain/models/supplier.dart';
import '../../data/purchasing_repository.dart';

enum POItemPickerTab { supplierProducts, allCatalog }

class _POLineItem {
  _POLineItem({
    required this.name,
    required this.sku,
    required this.variant,
    required this.available,
    required this.incoming,
    required this.aiRec,
    required this.qtyOrder,
    required this.unitCost,
    required this.imageAsset,
    this.productId,
    this.variantId,
  });

  final String name;
  final String sku;
  final String variant;
  final int available;
  final int incoming;
  final int aiRec;
  int qtyOrder;
  int unitCost;
  final String imageAsset;
  final String? productId;
  final String? variantId;
  bool isSelected = false;

  int get totalCost => qtyOrder * unitCost;
}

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

  void _onBusinessChanged() {
    if (!mounted) return;
    setState(() {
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

  Future<void> _loadDropdownData() async {
    setState(() {
      _isLoadingDropdowns = true;
      _dropdownError = null;
    });

    try {
      final bizId = CurrentBusinessService.instance.currentBusinessId;
      if (bizId == null || bizId.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isLoadingDropdowns = false;
          _dropdownError = 'No active business selected.';
          _suppliers = [];
          _locations = [];
          _supplierOptions.clear();
          _warehouseOptions.clear();
          _selectedSupplier = null;
          _selectedShipTo = null;
        });
        return;
      }

      final supps = await SupplierRepository().getSuppliers(businessId: bizId);
      final locs = await LocationRepository().getLocations(
        businessId: bizId,
        onlyActive: true,
      );

      if (!mounted) return;
      setState(() {
        _isLoadingDropdowns = false;
        _dropdownError = null;
        _suppliers = supps;
        _locations = locs;

        _supplierOptions.clear();
        _supplierOptions.addAll(_suppliers.map((s) => s.name));

        _warehouseOptions.clear();
        _warehouseOptions.addAll(_locations.map((l) => l.name));

        if (_suppliers.isNotEmpty) {
          if (widget.initialSupplierName != null &&
              _supplierOptions.contains(widget.initialSupplierName)) {
            _selectedSupplier = widget.initialSupplierName;
          } else if (widget.initialSupplierId != null) {
            final match = _suppliers
                .where((s) => s.id == widget.initialSupplierId)
                .firstOrNull;
            _selectedSupplier = match?.name ?? _supplierOptions.first;
          } else if (_selectedSupplier != null &&
              _supplierOptions.contains(_selectedSupplier)) {
            // Retain selected supplier if still valid
          } else {
            _selectedSupplier = _supplierOptions.first;
          }
        } else {
          _selectedSupplier = null;
        }

        if (_locations.isNotEmpty) {
          if (widget.initialLocationId != null) {
            final locMatch = _locations
                .where(
                  (l) =>
                      l.id == widget.initialLocationId ||
                      l.name == widget.initialLocationId,
                )
                .firstOrNull;
            _selectedShipTo = locMatch?.name ?? _warehouseOptions.first;
          } else if (_selectedShipTo != null &&
              _warehouseOptions.contains(_selectedShipTo)) {
            // Retain selected location if still valid
          } else {
            _selectedShipTo = _warehouseOptions.first;
          }
        } else {
          _selectedShipTo = null;
        }
      });

      await _loadCatalogVariants();
    } catch (e) {
      debugPrint('[CreatePurchaseOrderView] _loadDropdownData error: $e');
      if (mounted) {
        setState(() {
          _isLoadingDropdowns = false;
          _dropdownError = 'Failed to load suppliers or locations: $e';
          _suppliers = [];
          _locations = [];
          _supplierOptions.clear();
          _warehouseOptions.clear();
          _selectedSupplier = null;
          _selectedShipTo = null;
        });
      }
    }
  }

  Future<void> _loadCatalogVariants() async {
    String? bizId = CurrentBusinessService.instance.currentBusinessId;
    if (bizId == null || bizId.isEmpty || bizId.startsWith('biz_')) {
      bizId =
          await PurchasingRepository.instance.resolveCurrentBusinessId() ??
          CurrentBusinessService.instance.currentBusinessId;
    }
    if (bizId == null || bizId.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoadingVariants = false;
          _catalogError =
              'No active business selected. Please select a business.';
        });
      }
      return;
    }

    final destLocId = _locations
        .where((l) => l.name == _selectedShipTo)
        .firstOrNull
        ?.id;

    setState(() {
      _isLoadingVariants = true;
      _catalogError = null;
    });

    try {
      final variants = await PurchasingRepository.instance
          .getPurchasableVariants(
            businessId: bizId,
            destinationLocationId: destLocId,
          );
      if (mounted) {
        setState(() {
          _catalogVariants = variants;
          _catalogError = null;
        });
      }
    } catch (e) {
      debugPrint('[CreatePurchaseOrderView] load catalog variants error: $e');
      if (mounted) {
        setState(() {
          _catalogError = e.toString();
          _catalogVariants = const [];
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingVariants = false);
      }
    }
  }

  Future<void> _submitOrder({required bool isDraft}) async {
    if (_isSubmitting) return;

    if (_lineItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one item'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    for (final item in _lineItems) {
      if (item.qtyOrder <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item quantity must be greater than zero.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      if (item.unitCost < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Item unit cost cannot be negative.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    setState(() => _isSubmitting = true);

    try {
      final businessId = CurrentBusinessService.instance.currentBusinessId;
      if (businessId == null || businessId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please select or configure an active business first.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (_suppliers.isEmpty || _selectedSupplier == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'A valid supplier is required before submitting a purchase order.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      final suppId = _suppliers
          .where((s) => s.name == _selectedSupplier)
          .firstOrNull
          ?.id;
      if (suppId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Selected supplier is not valid for this business.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (_locations.isEmpty || _selectedShipTo == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'An active destination location is required before submitting a purchase order.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      final locId = _locations
          .where((l) => l.name == _selectedShipTo)
          .firstOrNull
          ?.id;
      if (locId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Selected destination location is not valid for this business.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final lines = _lineItems
          .map(
            (item) => {
              if (item.productId != null) 'product_id': item.productId,
              if (item.variantId != null) 'variant_id': item.variantId,
              'product_name': item.name,
              'sku': item.sku,
              'quantity': item.qtyOrder,
              'unit_cost_cents': item.unitCost * 100,
              'total_cost_cents': item.totalCost * 100,
            },
          )
          .toList();

      final res = await PurchasingRepository.instance.createPurchaseOrder(
        businessId: businessId,
        supplierId: suppId,
        destinationLocationId: locId,
        status: isDraft ? 'draft' : 'ordered',
        notes: _referenceController.text.trim(),
        lines: lines,
      );

      if (!mounted) return;

      if (res['id'] != null || res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isDraft
                  ? 'Purchase order draft saved.'
                  : 'Purchase order created successfully.',
            ),
            backgroundColor: const Color(0xFF181513),
            behavior: SnackBarBehavior.floating,
          ),
        );
        if (isDraft) {
          widget.onSaveDraft?.call();
        } else {
          widget.onCreateOrder?.call();
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Failed to save purchase order. Please check permissions.',
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _addVariantToLines(PurchasableVariant variant) {
    setState(() {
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
                            PurchasingRepository.instance.linkProductToSupplier(
                              productId: pid,
                              supplierId: selectedSuppId,
                            );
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

  Widget _buildDialogContent({
    required POItemPickerTab activeTab,
    required String searchQuery,
    required List<PurchasableVariant> supplierVariants,
    required List<PurchasableVariant> allVariants,
    required List<PurchasableVariant> visibleItems,
    required Set<String> selectedIds,
    required void Function(void Function()) onSetDialogState,
    required void Function(PurchasableVariant) onAddSingle,
    required VoidCallback onSwitchToAllCatalog,
  }) {
    if (_isLoadingVariants) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF181513)),
        ),
      );
    }

    if (_catalogError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEE2E2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFDC2626),
                  size: 24,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Failed to load catalog products',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _catalogError!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  _loadCatalogVariants();
                  onSetDialogState(() {});
                },
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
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
          ),
        ),
      );
    }

    if (activeTab == POItemPickerTab.supplierProducts &&
        supplierVariants.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.storefront_outlined,
                  color: Color(0xFFB45309),
                  size: 24,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'No products are linked to $_selectedSupplier yet.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'You can choose from your catalog and optionally link the products to this supplier for future purchase orders.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: onSwitchToAllCatalog,
                icon: const Icon(Icons.inventory_2_outlined, size: 15),
                label: const Text('Browse All Catalog Products'),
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
          ),
        ),
      );
    }

    if (allVariants.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                size: 44,
                color: Color(0xFF94A3B8),
              ),
              const SizedBox(height: 12),
              Text(
                "Your catalog doesn't have any purchasable products yet.",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (visibleItems.isEmpty) {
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
                'No products or SKUs match "$searchQuery"',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: visibleItems.length,
      separatorBuilder: (_, _) =>
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
      itemBuilder: (ctx, i) {
        final v = visibleItems[i];
        final checked = selectedIds.contains(v.variantId);
        return InkWell(
          onTap: () {
            onSetDialogState(() {
              if (checked) {
                selectedIds.remove(v.variantId);
              } else {
                selectedIds.add(v.variantId);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Checkbox(
                    value: checked,
                    activeColor: const Color(0xFF181513),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                    onChanged: (val) {
                      onSetDialogState(() {
                        if (val == true) {
                          selectedIds.add(v.variantId);
                        } else {
                          selectedIds.remove(v.variantId);
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 40,
                    height: 40,
                    color: const Color(0xFFF1F5F9),
                    child: (v.imageUrl != null && v.imageUrl!.isNotEmpty)
                        ? (v.imageUrl!.startsWith('http')
                              ? Image.network(
                                  v.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 20,
                                    color: Color(0xFF94A3B8),
                                  ),
                                )
                              : Image.asset(
                                  v.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 20,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ))
                        : const Icon(
                            Icons.checkroom_rounded,
                            size: 20,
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
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Cost: ₹${v.costPrice}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Stock: ${v.availableStock}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: v.availableStock > 0
                            ? const Color(0xFF16A34A)
                            : const Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () => onAddSingle(v),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF181513),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
        );
      },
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

  void _applyAIRecommendation() {
    setState(() {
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

  void _showCreateOrderConfirmation() {
    if (_suppliers.isEmpty || _selectedSupplier == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A valid supplier is required before submitting a purchase order.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_locations.isEmpty || _selectedShipTo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'An active destination location is required before submitting a purchase order.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_lineItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one item'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Create Purchase Order?',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'Send PO for $_totalQty items ($_subtotal subtotal) to $_selectedSupplier.\n\nEstimated Total: ₹${_estimatedTotal.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF181513),
            height: 1.4,
          ),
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
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _submitOrder(isDraft: false);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Create PO'),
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
                onChanged: (v) => setState(() => _selectedSupplier = v),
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
                  setState(() => _selectedShipTo = v);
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
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (val) {
                          if (matchingVariants.isNotEmpty) {
                            _addVariantToLines(matchingVariants.first);
                            _searchController.clear();
                            setState(() {});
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
                          setState(() {});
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
                    setState(() {});
                  },
                );
              },
            ),
          ),
      ],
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

  void _addScannedItem(String code) {
    setState(() {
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
                        onChanged: (v) => setState(() {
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
                            onChanged: (v) => setState(() {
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

  bool get _canSubmitOrder =>
      !_isSubmitting &&
      _lineItems.isNotEmpty &&
      _suppliers.isNotEmpty &&
      _selectedSupplier != null &&
      _locations.isNotEmpty &&
      _selectedShipTo != null &&
      _dropdownError == null;

  String _submitValidationMessage() {
    if (_dropdownError != null) {
      return 'Error loading dependencies: $_dropdownError';
    }
    if (_suppliers.isEmpty || _selectedSupplier == null) {
      return 'A valid supplier is required';
    }
    if (_locations.isEmpty || _selectedShipTo == null) {
      return 'An active destination location is required';
    }
    if (_lineItems.isEmpty) return 'Add at least one item';
    return '';
  }
}

// Helpers
class _FieldBlock extends StatelessWidget {
  const _FieldBlock({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

class _DropdownPill extends StatelessWidget {
  const _DropdownPill({
    required this.value,
    required this.options,
    required this.icon,
    required this.onChanged,
    this.placeholder,
    this.isLoading = false,
  });
  final String? value;
  final List<String> options;
  final IconData icon;
  final ValueChanged<String> onChanged;
  final String? placeholder;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final effectiveValue = options.contains(value) ? value : null;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: (options.isEmpty && !isLoading)
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 15,
            color: (options.isEmpty && !isLoading)
                ? const Color(0xFFDC2626)
                : const Color(0xFF181513),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: isLoading
                ? Row(
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Loading...',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  )
                : (options.isEmpty
                    ? Text(
                        placeholder ?? 'No options available',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFFDC2626),
                        ),
                      )
                    : DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: effectiveValue,
                          isExpanded: true,
                          hint: Text(
                            placeholder ?? 'Select...',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: const Color(0xFF94A3B8),
                            ),
                          ),
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: Color(0xFF64748B),
                          ),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF181513),
                          ),
                          onChanged: (v) {
                            if (v != null) onChanged(v);
                          },
                          items: options
                              .map(
                                (o) => DropdownMenuItem(
                                  value: o,
                                  child: Text(
                                    o,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      )),
          ),
        ],
      ),
    );
  }
}

class _Th extends StatelessWidget {
  const _Th(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF64748B),
      ),
    );
  }
}

class _TableActionBtn extends StatelessWidget {
  const _TableActionBtn({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF181513),
          ),
        ),
      ],
    );
  }
}
