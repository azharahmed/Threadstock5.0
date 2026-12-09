// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_purchase_order_view.dart';

extension _CreatePoDialogsAndSubmit on _CreatePurchaseOrderViewState {
  Future<void> _loadDropdownData() async {
    _updateState(() {
      _isLoadingDropdowns = true;
      _dropdownError = null;
    });

    try {
      final bizId = CurrentBusinessService.instance.currentBusinessId;
      if (bizId == null || bizId.isEmpty) {
        if (!mounted) return;
        _updateState(() {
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
      _updateState(() {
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
      AppLogger.warn('CreatePurchaseOrderView', '_loadDropdownData error: $e');
      if (mounted) {
        _updateState(() {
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
        _updateState(() {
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

    _updateState(() {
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
        _updateState(() {
          _catalogVariants = variants;
          _catalogError = null;
        });
      }
    } catch (e) {
      AppLogger.warn('CreatePurchaseOrderView', 'load catalog variants error: $e');
      if (mounted) {
        _updateState(() {
          _catalogError = e.toString();
          _catalogVariants = const [];
        });
      }
    } finally {
      if (mounted) {
        _updateState(() => _isLoadingVariants = false);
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

    _updateState(() => _isSubmitting = true);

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
      if (mounted) _updateState(() => _isSubmitting = false);
    }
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
