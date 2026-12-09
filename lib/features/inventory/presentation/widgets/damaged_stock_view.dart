import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/money/money_minor.dart';
import '../../data/inventory_ledger_repository.dart';
import '../../data/inventory_repository.dart';
import '../../data/location_repository.dart';
import '../../data/pending_stock_operation_store.dart';
import '../../data/product_repository.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/models/stock_location.dart';

/// Representation of an affected damaged or quarantined inventory record.
class DamagedStockRecord {
  final String balanceId;
  final String productId;
  final String productName;
  final String variantId;
  final String variantTitle;
  final String sku;
  final String locationId;
  final String locationName;
  final int damagedQty;
  final int availableQty;
  final String status; // 'Damaged' | 'Quarantined'
  final String reason;
  final String? notes;
  final DateTime reportedOn;
  final String? reportedBy;
  final double unitCost;
  final double lossValue;
  final int? unitCostMinor;
  final int? lossValueMinor;
  final String category;
  final String? ledgerId;

  const DamagedStockRecord({
    required this.balanceId,
    required this.productId,
    required this.productName,
    required this.variantId,
    required this.variantTitle,
    required this.sku,
    required this.locationId,
    required this.locationName,
    required this.damagedQty,
    this.availableQty = 0,
    required this.status,
    required this.reason,
    this.notes,
    required this.reportedOn,
    this.reportedBy,
    required this.unitCost,
    required this.lossValue,
    this.unitCostMinor,
    this.lossValueMinor,
    this.category = 'Apparel',
    this.ledgerId,
  });

  /// Canonical exact integer unit cost in minor units (paise/cents).
  int get effectiveUnitCostMinor =>
      unitCostMinor ?? MoneyMinor.fromMajor(unitCost);

  /// Canonical exact integer loss value in minor units (paise/cents).
  int get effectiveLossValueMinor =>
      lossValueMinor ?? MoneyMinor.fromMajor(lossValue);

  DamagedStockRecord copyWith({
    String? balanceId,
    String? productId,
    String? productName,
    String? variantId,
    String? variantTitle,
    String? sku,
    String? locationId,
    String? locationName,
    int? damagedQty,
    int? availableQty,
    String? status,
    String? reason,
    String? notes,
    DateTime? reportedOn,
    String? reportedBy,
    double? unitCost,
    double? lossValue,
    int? unitCostMinor,
    int? lossValueMinor,
    String? category,
    String? ledgerId,
  }) {
    return DamagedStockRecord(
      balanceId: balanceId ?? this.balanceId,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      variantId: variantId ?? this.variantId,
      variantTitle: variantTitle ?? this.variantTitle,
      sku: sku ?? this.sku,
      locationId: locationId ?? this.locationId,
      locationName: locationName ?? this.locationName,
      damagedQty: damagedQty ?? this.damagedQty,
      availableQty: availableQty ?? this.availableQty,
      status: status ?? this.status,
      reason: reason ?? this.reason,
      notes: notes ?? this.notes,
      reportedOn: reportedOn ?? this.reportedOn,
      reportedBy: reportedBy ?? this.reportedBy,
      unitCost: unitCost ?? this.unitCost,
      lossValue: lossValue ?? this.lossValue,
      unitCostMinor: unitCostMinor ?? this.unitCostMinor,
      lossValueMinor: lossValueMinor ?? this.lossValueMinor,
      category: category ?? this.category,
      ledgerId: ledgerId ?? this.ledgerId,
    );
  }
}

class DamagedStockView extends StatefulWidget {
  final VoidCallback? onBack;
  final String? initialProductId;
  final String? initialVariantId;
  final String? initialLocationId;
  final String? businessId;
  final InventoryRepository? inventoryRepository;
  final ProductRepository? productRepository;
  final LocationRepository? locationRepository;
  final InventoryLedgerRepository? ledgerRepository;
  final List<DamagedStockRecord>? testingRecords;
  final bool simulateErrorForTesting;

  const DamagedStockView({
    super.key,
    this.onBack,
    this.initialProductId,
    this.initialVariantId,
    this.initialLocationId,
    this.businessId,
    this.inventoryRepository,
    this.productRepository,
    this.locationRepository,
    this.ledgerRepository,
    this.testingRecords,
    this.simulateErrorForTesting = false,
  });

  @override
  State<DamagedStockView> createState() => _DamagedStockViewState();
}

class _DamagedStockViewState extends State<DamagedStockView> {
  late final InventoryRepository _inventoryRepo;
  late final ProductRepository _productRepo;
  late final LocationRepository _locationRepo;

  bool _isLoading = true;
  String? _errorMessage;

  List<StockLocation> _locations = [];
  List<Product> _allProducts = [];
  List<DamagedStockRecord> _allRecords = [];

  String _selectedLocationId = 'all';
  String _selectedStatus = 'All';
  String _searchQuery = '';
  DamagedStockRecord? _selectedRecord;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _inventoryRepo = widget.inventoryRepository ?? InventoryRepository();
    _productRepo = widget.productRepository ?? ProductRepository();
    _locationRepo = widget.locationRepository ?? LocationRepository();

    if (widget.initialLocationId != null &&
        widget.initialLocationId!.isNotEmpty &&
        widget.initialLocationId != 'none') {
      _selectedLocationId = widget.initialLocationId!;
    }

    _loadData();
  }

  @override
  void didUpdateWidget(covariant DamagedStockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialLocationId != oldWidget.initialLocationId &&
        widget.initialLocationId != null &&
        widget.initialLocationId != 'none') {
      _selectedLocationId = widget.initialLocationId!;
      _loadData();
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (widget.simulateErrorForTesting) {
      setState(() {
        _errorMessage = 'Database connection timeout';
        _isLoading = false;
      });
      return;
    }

    if (widget.testingRecords != null) {
      final derivedLocs = <StockLocation>[];
      final seenLocIds = <String>{};
      for (final r in widget.testingRecords!) {
        if (!seenLocIds.contains(r.locationId)) {
          seenLocIds.add(r.locationId);
          derivedLocs.add(StockLocation(
            id: r.locationId,
            name: r.locationName,
            businessId: widget.businessId ?? 'business-1',
            locationType: 'store',
            status: 'active',
            createdAt: DateTime.now(),
          ));
        }
      }
      setState(() {
        _locations = derivedLocs;
        _allRecords = List.from(widget.testingRecords!);
        _isLoading = false;
        if (_allRecords.isNotEmpty) {
          _selectedRecord = _allRecords.first;
        }
      });
      return;
    }

    try {
      final locs = await _locationRepo.getLocations(
        businessId: widget.businessId,
      );
      final prods = await _productRepo.getProducts(
        businessId: widget.businessId,
      );

      _locations = locs;
      _allProducts = prods.where((p) => p.status == 'active').toList();

      final records = await _fetchDamagedRecords(locs, _allProducts);

      if (mounted) {
        setState(() {
          _allRecords = records;
          _isLoading = false;
          if (_allRecords.isNotEmpty) {
            _selectedRecord = _allRecords.first;
          } else {
            _selectedRecord = null;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<List<DamagedStockRecord>> _fetchDamagedRecords(
    List<StockLocation> locations,
    List<Product> products,
  ) async {
    final Map<String, String> locationNameMap = {
      for (final l in locations) l.id: l.name,
    };

    final Map<String, ProductVariant> variantMap = {};
    final Map<String, Product> variantProductMap = {};

    for (final p in products) {
      final vars = await _productRepo.getProductVariants(p.id);
      for (final v in vars) {
        variantMap[v.id] = v;
        variantProductMap[v.id] = p;
      }
    }

    final List<DamagedStockRecord> result = [];

    final isSpecificLoc =
        _selectedLocationId != 'all' &&
        _selectedLocationId != 'All Locations' &&
        _selectedLocationId.isNotEmpty;

    final balances = await _inventoryRepo.getDamagedBalances(
      businessId: widget.businessId,
      locationId: isSpecificLoc ? _selectedLocationId : null,
    );

    // Filter out standard stock with 0 damaged quantity (Requirement 11)
    final nonZeroBalances = balances.where((b) {
      final dQty = (b['damaged_qty'] as num?)?.toInt() ?? 0;
      return dQty > 0;
    }).toList();

    for (final b in nonZeroBalances) {
      final variantId = b['variant_id'] as String? ?? '';
      final locId = b['location_id'] as String? ?? '';
      final damagedQty = (b['damaged_qty'] as num?)?.toInt() ?? 0;
      final availableQty = (b['available_qty'] as num?)?.toInt() ?? 0;
      final balanceId = b['id'] as String? ?? variantId;

      final variant = variantMap[variantId];
      final product = variantProductMap[variantId];

      final productName = product?.name ?? 'Unknown Product';
      final variantTitle = variant?.title.isNotEmpty == true
          ? variant!.title
          : 'Standard Variant';
      final sku = variant?.sku.isNotEmpty == true
          ? variant!.sku
          : (variantId.length >= 8 ? variantId.substring(0, 8).toUpperCase() : variantId);
      final locationName = locationNameMap[locId] ?? 'Primary Warehouse';
      final unitCostMinor =
          variant?.costPriceCents ?? variant?.retailPriceCents ?? 0;
      final lossValueMinor = MoneyMinor.multiply(unitCostMinor, damagedQty);
      final unitCost = MoneyMinor.toMajorDouble(unitCostMinor);
      final lossValue = MoneyMinor.toMajorDouble(lossValueMinor);

      // Determine Quarantine vs Damaged status and reason from ledger or balance metadata
      final rawStatus = b['status'] as String?;
      final rawReason = b['reason'] as String?;
      final isQuarantine = rawStatus == 'quarantine' ||
          (rawReason != null && rawReason.toLowerCase().contains('quarantine'));

      result.add(
        DamagedStockRecord(
          balanceId: balanceId,
          productId: product?.id ?? '',
          productName: productName,
          variantId: variantId,
          variantTitle: variantTitle,
          sku: sku,
          locationId: locId,
          locationName: locationName,
          damagedQty: damagedQty,
          availableQty: availableQty,
          status: isQuarantine ? 'Quarantined' : 'Damaged',
          reason: rawReason ?? (isQuarantine ? 'Pending Quality Review' : 'Physical Defect / Torn'),
          notes: b['notes'] as String?,
          reportedOn: b['updated_at'] != null
              ? DateTime.tryParse(b['updated_at'].toString()) ?? DateTime.now()
              : DateTime.now(),
          reportedBy: b['reported_by'] as String? ?? 'Store Staff',
          unitCost: unitCost,
          lossValue: lossValue,
          unitCostMinor: unitCostMinor,
          lossValueMinor: lossValueMinor,
          category: product?.tags.isNotEmpty == true ? product!.tags.first : 'Apparel',
        ),
      );
    }

    return result;
  }

  List<DamagedStockRecord> get _filteredRecords {
    return _allRecords.where((item) {
      // 1. Location filter (Requirement 12)
      if (_selectedLocationId != 'all' &&
          _selectedLocationId != 'All Locations' &&
          _selectedLocationId.isNotEmpty) {
        if (item.locationId != _selectedLocationId &&
            item.locationName.toLowerCase() != _selectedLocationId.toLowerCase()) {
          return false;
        }
      }

      // 2. Status filter
      if (_selectedStatus != 'All') {
        if (item.status.toLowerCase() != _selectedStatus.toLowerCase()) {
          return false;
        }
      }

      // 3. Search query
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchesProduct = item.productName.toLowerCase().contains(q);
        final matchesSku = item.sku.toLowerCase().contains(q);
        final matchesVariant = item.variantTitle.toLowerCase().contains(q);
        final matchesReason = item.reason.toLowerCase().contains(q);
        if (!matchesProduct && !matchesSku && !matchesVariant && !matchesReason) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  int get _totalDamagedUnits {
    return _filteredRecords
        .where((r) => r.status == 'Damaged')
        .fold<int>(0, (sum, r) => sum + r.damagedQty);
  }

  int get _totalQuarantinedUnits {
    return _filteredRecords
        .where((r) => r.status == 'Quarantined')
        .fold<int>(0, (sum, r) => sum + r.damagedQty);
  }

  int get _affectedSkusCount {
    return _filteredRecords.map((r) => r.sku).toSet().length;
  }

  int get _totalLossValueMinor {
    return _filteredRecords.fold<int>(
      0,
      (sum, r) => sum + r.effectiveLossValueMinor,
    );
  }

  Future<void> _handleRestoreSellable(DamagedStockRecord record) async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      _showFeedback(
        'Access Denied: You do not have inventory.adjust permission.',
        isError: true,
      );
      return;
    }

    final qtyController = TextEditingController(text: record.damagedQty.toString());
    final reasonController = TextEditingController(
      text: record.status == 'Quarantined' ? 'Approved Quality Review' : 'Item repaired and inspected',
    );
    final notesController = TextEditingController();
    String? dialogError;

    try {
      await showDialog(
      context: context,
      barrierDismissible: !_isSubmitting,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.restore_from_trash_rounded,
                      color: Color(0xFF16A34A),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    record.status == 'Quarantined'
                        ? 'Release from Quarantine'
                        : 'Restore to Sellable Stock',
                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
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
                      'Move units back into sellable available inventory. This will log an immutable audit ledger transaction.',
                      style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey('restore_damaged_qty_field'),
                      controller: qtyController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Quantity to Restore (Max: ${record.damagedQty})',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        final parsed = int.tryParse(val);
                        setDState(() {
                          if (parsed == null || parsed <= 0) {
                            dialogError = 'Enter a valid positive number';
                          } else if (parsed > record.damagedQty) {
                            dialogError = 'Quantity cannot exceed ${record.damagedQty}';
                          } else {
                            dialogError = null;
                          }
                        });
                      },
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 6),
                      Text(dialogError!, style: GoogleFonts.inter(fontSize: 12, color: Colors.red)),
                    ],
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('restore_damaged_reason_field'),
                      controller: reasonController,
                      decoration: InputDecoration(
                        labelText: 'Reason (Required for audit compliance)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: notesController,
                      decoration: InputDecoration(
                        labelText: 'Additional Notes (Optional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _isSubmitting ? null : () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () async {
                          final qty = int.tryParse(qtyController.text);
                          final reason = reasonController.text.trim();
                          if (qty == null || qty <= 0 || qty > record.damagedQty) {
                            setDState(() => dialogError = 'Valid quantity between 1 and ${record.damagedQty} required');
                            return;
                          }
                          if (reason.isEmpty) {
                            setDState(() => dialogError = 'Audit reason is required');
                            return;
                          }

                          final uId = AuthService.instance.currentUser?.id ?? 'anonymous';
                          final bId = widget.businessId ?? 'default';
                          final notes = notesController.text.trim().isNotEmpty
                              ? notesController.text.trim()
                              : null;

                          final pendingOp = PendingStockOperationStore.instance.findMatchingDamagedIntent(
                            businessId: bId,
                            userId: uId,
                            locationId: record.locationId,
                            variantId: record.variantId,
                            action: 'restore_sellable',
                            quantity: qty,
                            reason: reason,
                            referenceType: 'damaged_stock',
                            notes: notes,
                          );
                          final operationId = pendingOp?.operationId ??
                              PendingStockOperationStore.generateOperationId();

                          // Persist in-flight record to durable store before dispatch
                          try {
                            await PendingStockOperationStore.instance.recordInFlight(
                              PendingStockOperation(
                                operationId: operationId,
                                businessId: bId,
                                userId: uId,
                                locationId: record.locationId,
                                variantId: record.variantId,
                                sku: record.sku,
                                productName: record.productName,
                                variantTitle: record.variantTitle,
                                quantityDelta: qty,
                                expectedCurrentQty: record.damagedQty,
                                reason: reason,
                                adjustmentType: 'restore_sellable',
                                operationCategory: 'damaged_stock',
                                referenceType: 'damaged_stock',
                                notes: notes,
                                dispatchedAt: DateTime.now(),
                                status: 'in_flight',
                              ),
                            );
                          } catch (storeErr) {
                            setDState(() => dialogError = 'Failed to persist operation locally: $storeErr');
                            return;
                          }

                          setDState(() => _isSubmitting = true);
                          setState(() => _isSubmitting = true);

                          try {
                            final res = await _inventoryRepo.recordDamagedStock(
                              businessId: bId,
                              locationId: record.locationId,
                              variantId: record.variantId,
                              action: 'restore_sellable',
                              quantity: qty,
                              reason: reason,
                              referenceType: 'damaged_stock',
                              notes: notes,
                              idempotencyKey: operationId,
                            );

                            await PendingStockOperationStore.instance.markResolved(
                              operationId,
                              isReplay: res['idempotent_replay'] == true,
                            );

                            if (ctx.mounted) {
                              Navigator.of(dCtx).pop();
                            }

                            _showFeedback('$qty units restored to available stock successfully.');
                            await _loadData();
                          } catch (e) {
                            final errStr = e.toString();
                            final isDefinite = errStr.contains('22003') ||
                                errStr.contains('42501') ||
                                errStr.contains('22023') ||
                                errStr.contains('23503') ||
                                errStr.contains('PT409');
                            if (isDefinite) {
                              await PendingStockOperationStore.instance.markRejected(
                                operationId,
                                error: errStr,
                              );
                            } else {
                              await PendingStockOperationStore.instance.markUncertain(
                                operationId,
                                error: errStr,
                              );
                            }
                            setDState(() => dialogError = errStr);
                          } finally {
                            if (mounted) {
                              setState(() => _isSubmitting = false);
                            }
                          }
                        },
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Confirm Restore'),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      qtyController.dispose();
      reasonController.dispose();
      notesController.dispose();
    }
  }

  Future<void> _handleWriteOff(DamagedStockRecord record) async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      _showFeedback(
        'Access Denied: You do not have inventory.adjust permission.',
        isError: true,
      );
      return;
    }

    final qtyController = TextEditingController(text: record.damagedQty.toString());
    final reasonController = TextEditingController(text: 'Discarded due to unrepairable defect');
    final notesController = TextEditingController();
    String? dialogError;

    try {
      await showDialog(
      context: context,
      barrierDismissible: !_isSubmitting,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.delete_forever_rounded,
                      color: Color(0xFFDC2626),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Write Off Damaged Stock',
                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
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
                      'Permanently remove damaged units from inventory and record disposal loss. This operation cannot be undone.',
                      style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey('writeoff_damaged_qty_field'),
                      controller: qtyController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Quantity to Write Off (Max: ${record.damagedQty})',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        final parsed = int.tryParse(val);
                        setDState(() {
                          if (parsed == null || parsed <= 0) {
                            dialogError = 'Enter a valid positive number';
                          } else if (parsed > record.damagedQty) {
                            dialogError = 'Quantity cannot exceed ${record.damagedQty}';
                          } else {
                            dialogError = null;
                          }
                        });
                      },
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 6),
                      Text(dialogError!, style: GoogleFonts.inter(fontSize: 12, color: Colors.red)),
                    ],
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('writeoff_damaged_reason_field'),
                      controller: reasonController,
                      decoration: InputDecoration(
                        labelText: 'Write-Off Reason (Required)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: notesController,
                      decoration: InputDecoration(
                        labelText: 'Disposal Method / Notes',
                        hintText: 'e.g. Scrapped, Recycled, Disposed by sanitation',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _isSubmitting ? null : () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () async {
                          final qty = int.tryParse(qtyController.text);
                          final reason = reasonController.text.trim();
                          if (qty == null || qty <= 0 || qty > record.damagedQty) {
                            setDState(() => dialogError = 'Valid quantity between 1 and ${record.damagedQty} required');
                            return;
                          }
                          if (reason.isEmpty) {
                            setDState(() => dialogError = 'Write-off reason is required');
                            return;
                          }

                          final uId = AuthService.instance.currentUser?.id ?? 'anonymous';
                          final bId = widget.businessId ?? 'default';
                          final notes = notesController.text.trim().isNotEmpty
                              ? notesController.text.trim()
                              : null;

                          final pendingOp = PendingStockOperationStore.instance.findMatchingDamagedIntent(
                            businessId: bId,
                            userId: uId,
                            locationId: record.locationId,
                            variantId: record.variantId,
                            action: 'write_off',
                            quantity: qty,
                            reason: reason,
                            referenceType: 'damaged_stock',
                            notes: notes,
                          );
                          final operationId = pendingOp?.operationId ??
                              PendingStockOperationStore.generateOperationId();

                          // Persist in-flight record to durable store before dispatch
                          try {
                            await PendingStockOperationStore.instance.recordInFlight(
                              PendingStockOperation(
                                operationId: operationId,
                                businessId: bId,
                                userId: uId,
                                locationId: record.locationId,
                                variantId: record.variantId,
                                sku: record.sku,
                                productName: record.productName,
                                variantTitle: record.variantTitle,
                                quantityDelta: qty,
                                expectedCurrentQty: record.damagedQty,
                                reason: reason,
                                adjustmentType: 'write_off',
                                operationCategory: 'damaged_stock',
                                referenceType: 'damaged_stock',
                                notes: notes,
                                dispatchedAt: DateTime.now(),
                                status: 'in_flight',
                              ),
                            );
                          } catch (storeErr) {
                            setDState(() => dialogError = 'Failed to persist operation locally: $storeErr');
                            return;
                          }

                          setDState(() => _isSubmitting = true);
                          setState(() => _isSubmitting = true);

                          try {
                            final res = await _inventoryRepo.recordDamagedStock(
                              businessId: bId,
                              locationId: record.locationId,
                              variantId: record.variantId,
                              action: 'write_off',
                              quantity: qty,
                              reason: reason,
                              referenceType: 'damaged_stock',
                              notes: notes,
                              idempotencyKey: operationId,
                            );

                            await PendingStockOperationStore.instance.markResolved(
                              operationId,
                              isReplay: res['idempotent_replay'] == true,
                            );

                            if (ctx.mounted) {
                              Navigator.of(dCtx).pop();
                            }

                            _showFeedback('$qty units written off from stock ledger.', isDestructive: true);
                            await _loadData();
                          } catch (e) {
                            final errStr = e.toString();
                            final isDefinite = errStr.contains('22003') ||
                                errStr.contains('42501') ||
                                errStr.contains('22023') ||
                                errStr.contains('23503') ||
                                errStr.contains('PT409');
                            if (isDefinite) {
                              await PendingStockOperationStore.instance.markRejected(
                                operationId,
                                error: errStr,
                              );
                            } else {
                              await PendingStockOperationStore.instance.markUncertain(
                                operationId,
                                error: errStr,
                              );
                            }
                            setDState(() => dialogError = errStr);
                          } finally {
                            if (mounted) {
                              setState(() => _isSubmitting = false);
                            }
                          }
                        },
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Confirm Write-Off'),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      qtyController.dispose();
      reasonController.dispose();
      notesController.dispose();
    }
  }

  Future<void> _showRecordDamagedDialog() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      _showFeedback(
        'Access Denied: You do not have inventory.adjust permission.',
        isError: true,
      );
      return;
    }

    String selectedLocId = widget.initialLocationId ??
        (_selectedRecord?.locationId ??
            (_selectedLocationId != 'all' && _selectedLocationId.isNotEmpty
                ? _selectedLocationId
                : (_locations.isNotEmpty ? _locations.first.id : '')));
    String? selectedProdId = widget.initialProductId ??
        _selectedRecord?.productId ??
        (_allProducts.isNotEmpty ? _allProducts.first.id : null);
    List<ProductVariant> currentVariants = [];
    String? selectedVarId = widget.initialVariantId ?? _selectedRecord?.variantId;
    int availableStock = 0;
    String statusType = 'Damaged'; // 'Damaged' | 'Quarantined'

    final qtyController = TextEditingController(text: '1');
    final reasonController = TextEditingController();
    final notesController = TextEditingController();
    String? dialogError;

    try {
    if (selectedProdId != null) {
      currentVariants = await _productRepo.getProductVariants(selectedProdId);
      if (currentVariants.isNotEmpty) {
        if (selectedVarId == null || !currentVariants.any((v) => v.id == selectedVarId)) {
          selectedVarId = currentVariants.first.id;
        }
        final b = await _inventoryRepo.getVariantBalances(
          variantId: selectedVarId,
          locationId: selectedLocId,
        );
        availableStock = b['available'] ?? 0;
      }
    }

    if (!mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: !_isSubmitting,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFDC2626),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Record Damaged or Quarantined Stock',
                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Moves units from sellable stock into the damage/quarantine isolation ledger.',
                        style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
                      ),
                      const SizedBox(height: 16),

                      // Location
                      DropdownButtonFormField<String>(
                        initialValue: selectedLocId.isNotEmpty ? selectedLocId : null,
                        style: ThreadStockTheme.formText(),
                        decoration: InputDecoration(
                          labelText: 'Location',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        items: _locations.map((loc) {
                          return DropdownMenuItem(
                            value: loc.id,
                            child: Text(loc.name, style: ThreadStockTheme.formText()),
                          );
                        }).toList(),
                        onChanged: (val) async {
                          if (val == null) return;
                          selectedLocId = val;
                          if (selectedVarId != null) {
                            final b = await _inventoryRepo.getVariantBalances(
                              variantId: selectedVarId!,
                              locationId: selectedLocId,
                            );
                            setDState(() => availableStock = b['available'] ?? 0);
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      // Product
                      DropdownButtonFormField<String>(
                        initialValue: selectedProdId,
                        style: ThreadStockTheme.formText(),
                        decoration: InputDecoration(
                          labelText: 'Product',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        items: _allProducts.map((p) {
                          return DropdownMenuItem(
                            value: p.id,
                            child: Text(p.name, overflow: TextOverflow.ellipsis, style: ThreadStockTheme.formText()),
                          );
                        }).toList(),
                        onChanged: (val) async {
                          if (val == null) return;
                          selectedProdId = val;
                          final vars = await _productRepo.getProductVariants(val);
                          selectedVarId = vars.isNotEmpty ? vars.first.id : null;
                          currentVariants = vars;
                          if (selectedVarId != null) {
                            final b = await _inventoryRepo.getVariantBalances(
                              variantId: selectedVarId!,
                              locationId: selectedLocId,
                            );
                            availableStock = b['available'] ?? 0;
                          }
                          setDState(() {});
                        },
                      ),
                      const SizedBox(height: 14),

                      // Variant
                      DropdownButtonFormField<String>(
                        initialValue: selectedVarId,
                        style: ThreadStockTheme.formText(),
                        decoration: InputDecoration(
                          labelText: 'Variant / SKU',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        items: currentVariants.map((v) {
                          return DropdownMenuItem(
                            value: v.id,
                            child: Text('${v.title} (${v.sku})', style: ThreadStockTheme.formText()),
                          );
                        }).toList(),
                        onChanged: (val) async {
                          if (val == null) return;
                          selectedVarId = val;
                          final b = await _inventoryRepo.getVariantBalances(
                            variantId: val,
                            locationId: selectedLocId,
                          );
                          setDState(() => availableStock = b['available'] ?? 0);
                        },
                      ),
                      const SizedBox(height: 14),

                      // Status Type (Damaged vs Quarantined)
                      DropdownButtonFormField<String>(
                        initialValue: statusType,
                        style: ThreadStockTheme.formText(),
                        decoration: InputDecoration(
                          labelText: 'Condition / Status Category',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Damaged',
                            child: Text('Damaged (Physical defect / broken)', style: TextStyle(color: Color(0xFFDC2626))),
                          ),
                          DropdownMenuItem(
                            value: 'Quarantined',
                            child: Text('Quarantined (Restricted / pending review)', style: TextStyle(color: Color(0xFFD97706))),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDState(() => statusType = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      // Quantity
                      TextFormField(
                        key: const ValueKey('record_damaged_qty_field'),
                        controller: qtyController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Quantity (Available sellable: $availableStock)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        onChanged: (val) {
                          final parsed = int.tryParse(val);
                          setDState(() {
                            if (parsed == null || parsed <= 0) {
                              dialogError = 'Enter a valid positive number';
                            } else if (parsed > availableStock) {
                              dialogError = 'Quantity exceeds available stock ($availableStock)';
                            } else {
                              dialogError = null;
                            }
                          });
                        },
                      ),
                      if (dialogError != null) ...[
                        const SizedBox(height: 6),
                        Text(dialogError!, style: GoogleFonts.inter(fontSize: 12, color: Colors.red)),
                      ],
                      const SizedBox(height: 14),

                      // Reason
                      TextField(
                        key: const ValueKey('record_damaged_reason_field'),
                        controller: reasonController,
                        decoration: InputDecoration(
                          labelText: 'Reason for Damage / Quarantine (Required)',
                          hintText: statusType == 'Quarantined'
                              ? 'e.g. Batch inspection, Fabric discoloration'
                              : 'e.g. Torn seam, Water ingress, Zipper broken',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Notes
                      TextField(
                        controller: notesController,
                        decoration: InputDecoration(
                          labelText: 'Internal Notes (Optional)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _isSubmitting ? null : () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () async {
                          final qty = int.tryParse(qtyController.text);
                          final reason = reasonController.text.trim();
                          if (selectedVarId == null) {
                            setDState(() => dialogError = 'Please select a variant');
                            return;
                          }
                          if (qty == null || qty <= 0 || (availableStock > 0 && qty > availableStock)) {
                            setDState(() => dialogError = 'Valid quantity between 1 and $availableStock required');
                            return;
                          }
                          if (reason.isEmpty) {
                            setDState(() => dialogError = 'Reason is required for audit trail');
                            return;
                          }

                          final uId = AuthService.instance.currentUser?.id ?? 'anonymous';
                          final bId = widget.businessId ?? 'default';
                          final notes = notesController.text.trim().isNotEmpty
                              ? notesController.text.trim()
                              : null;
                          final refType = statusType == 'Quarantined' ? 'quarantine' : 'damaged_stock';

                          final pendingOp = PendingStockOperationStore.instance.findMatchingDamagedIntent(
                            businessId: bId,
                            userId: uId,
                            locationId: selectedLocId,
                            variantId: selectedVarId!,
                            action: 'mark_damaged',
                            quantity: qty,
                            reason: reason,
                            referenceType: refType,
                            notes: notes,
                          );
                          final operationId = pendingOp?.operationId ??
                              PendingStockOperationStore.generateOperationId();

                          // Persist in-flight record to durable store before dispatch
                          try {
                            await PendingStockOperationStore.instance.recordInFlight(
                              PendingStockOperation(
                                operationId: operationId,
                                businessId: bId,
                                userId: uId,
                                locationId: selectedLocId,
                                variantId: selectedVarId!,
                                quantityDelta: qty,
                                expectedCurrentQty: availableStock,
                                reason: reason,
                                adjustmentType: 'mark_damaged',
                                operationCategory: 'damaged_stock',
                                referenceType: refType,
                                referenceId: null,
                                notes: notes,
                                dispatchedAt: DateTime.now(),
                                status: 'in_flight',
                              ),
                            );
                          } catch (storeErr) {
                            setDState(() => dialogError = 'Failed to persist operation locally: $storeErr');
                            return;
                          }

                          setDState(() => _isSubmitting = true);
                          setState(() => _isSubmitting = true);

                          try {
                            final res = await _inventoryRepo.recordDamagedStock(
                              businessId: bId,
                              locationId: selectedLocId,
                              variantId: selectedVarId!,
                              action: 'mark_damaged',
                              quantity: qty,
                              reason: reason,
                              referenceType: refType,
                              notes: notes,
                              idempotencyKey: operationId,
                            );

                            await PendingStockOperationStore.instance.markResolved(
                              operationId,
                              isReplay: res['idempotent_replay'] == true,
                            );

                            if (ctx.mounted) {
                              Navigator.of(dCtx).pop();
                            }

                            _showFeedback('$qty units moved to $statusType successfully.');
                            await _loadData();
                          } catch (e) {
                            final errStr = e.toString();
                            final isDefinite = errStr.contains('22003') ||
                                errStr.contains('42501') ||
                                errStr.contains('22023') ||
                                errStr.contains('23503') ||
                                errStr.contains('PT409');
                            if (isDefinite) {
                              await PendingStockOperationStore.instance.markRejected(
                                operationId,
                                error: errStr,
                              );
                            } else {
                              await PendingStockOperationStore.instance.markUncertain(
                                operationId,
                                error: errStr,
                              );
                            }
                            setDState(() => dialogError = errStr);
                          } finally {
                            if (mounted) {
                              setState(() => _isSubmitting = false);
                            }
                          }
                        },
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Record Stock'),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      qtyController.dispose();
      reasonController.dispose();
      notesController.dispose();
    }
  }

  void _showFeedback(String message, {bool isError = false, bool isDestructive = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError
                  ? Icons.error_outline_rounded
                  : (isDestructive
                      ? Icons.delete_outline_rounded
                      : Icons.check_circle_outline_rounded),
              color: isError || isDestructive ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1B18),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(20),
        duration: const Duration(milliseconds: 3000),
      ),
    );
  }

  String _formatMinorCurrency(int minorUnits) =>
      MoneyMinor.formatWholeOrExact(minorUnits);

  String _formatDate(DateTime dt) {
    final d = dt.toLocal();
    final y = d.year;
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        color: const Color(0xFFF9FAFB),
        padding: const EdgeInsets.all(40),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2.5),
              SizedBox(height: 16),
              Text(
                'Loading damaged and quarantined inventory...',
                style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    // Requirement 15: Error != Empty
    if (_errorMessage != null) {
      return Container(
        color: const Color(0xFFF9FAFB),
        padding: const EdgeInsets.all(40),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(32),
            constraints: const BoxConstraints(maxWidth: 480),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 44,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(height: 16),
                Text(
                  'Unable to load damaged stock',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _loadData,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final hasNoDataAtAll = _allRecords.isEmpty;

    return Container(
      color: const Color(0xFFF9FAFB),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header (Requirement 4)
          _buildHeader(),
          const SizedBox(height: 16),

          Builder(
            builder: (context) {
              final unresolvedOps = PendingStockOperationStore.instance
                  .getUnresolvedForDamagedStock(widget.businessId ?? 'default');
              if (unresolvedOps.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _buildUnresolvedOperationsBanner(unresolvedOps),
              );
            },
          ),

          // Requirement 13: True Empty State (when 0 damaged items exist across the scope)
          if (hasNoDataAtAll)
            _buildTrueEmptyState()
          else ...[
            // 2. Top Summary Cards (Requirement 5)
            _buildSummaryMetrics(),
            const SizedBox(height: 20),

            // 3. Filters Bar (Requirement 6 & 12)
            _buildFilterBar(),
            const SizedBox(height: 16),

            // 4. Main Body: Table + Inspector (Requirement 7 & 8)
            Expanded(
              child: _buildMainContent(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnresolvedOperationsBanner(List<PendingStockOperation> ops) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Color(0xFFD97706), size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${ops.length} damaged stock operation(s) have uncertain outcome from network interruption. Retrying will safely verify state without duplicate stock movement.',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF92400E),
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              for (final op in ops) {
                try {
                  final res = await _inventoryRepo.recordDamagedStock(
                    businessId: op.businessId,
                    locationId: op.locationId,
                    variantId: op.variantId,
                    action: op.adjustmentType ?? 'mark_damaged',
                    quantity: op.quantityDelta,
                    reason: op.reason,
                    referenceType: op.referenceType,
                    referenceId: op.referenceId,
                    notes: op.notes,
                    idempotencyKey: op.operationId,
                  );
                  await PendingStockOperationStore.instance.markResolved(
                    op.operationId,
                    isReplay: res['idempotent_replay'] == true,
                  );
                } catch (e) {
                  final errStr = e.toString();
                  if (errStr.contains('22003') ||
                      errStr.contains('42501') ||
                      errStr.contains('22023') ||
                      errStr.contains('23503') ||
                      errStr.contains('PT409')) {
                    await PendingStockOperationStore.instance.markRejected(
                      op.operationId,
                      error: errStr,
                    );
                  }
                }
              }
              await _loadData();
              if (mounted) setState(() {});
            },
            child: const Text('Reconcile Now'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        if (widget.onBack != null) ...[
          IconButton(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back to inventory',
            color: const Color(0xFF374151),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Damaged Stock & Quarantine',
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Track damaged, quarantined, and restricted inventory by location.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
        OutlinedButton.icon(
          onPressed: _loadData,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Refresh'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF374151),
            side: const BorderSide(color: Color(0xFFD1D5DB)),
            backgroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(width: 10),
        if (AuthorizationService.instance.can('inventory.adjust'))
          ElevatedButton.icon(
            onPressed: _showRecordDamagedDialog,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Record Damaged Stock'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
      ],
    );
  }

  Widget _buildSummaryMetrics() {
    return Row(
      children: [
        Expanded(
          child: _buildMetricCard(
            label: 'Damaged Units',
            value: _totalDamagedUnits.toString(),
            icon: Icons.broken_image_outlined,
            iconColor: const Color(0xFFDC2626),
            iconBg: const Color(0xFFFEF2F2),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _buildMetricCard(
            label: 'Quarantined Units',
            value: _totalQuarantinedUnits.toString(),
            icon: Icons.shield_outlined,
            iconColor: const Color(0xFFD97706),
            iconBg: const Color(0xFFFFFBEB),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _buildMetricCard(
            label: 'Affected SKUs',
            value: _affectedSkusCount.toString(),
            icon: Icons.grid_view_rounded,
            iconColor: const Color(0xFF4B5563),
            iconBg: const Color(0xFFF3F4F6),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _buildMetricCard(
            label: 'Estimated Loss Value',
            value: _formatMinorCurrency(_totalLossValueMinor),
            icon: Icons.currency_rupee_rounded,
            iconColor: const Color(0xFFDC2626),
            iconBg: const Color(0xFFFEF2F2),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          // Location Filter (Requirement 12)
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: (_selectedLocationId == 'all' || _locations.any((loc) => loc.id == _selectedLocationId))
                  ? _selectedLocationId
                  : 'all',
              style: ThreadStockTheme.formText(),
              decoration: InputDecoration(
                labelText: 'Location',
                labelStyle: GoogleFonts.inter(fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(
                  value: 'all',
                  child: Text('All Locations', style: TextStyle(fontSize: 13)),
                ),
                ..._locations.map((loc) {
                  return DropdownMenuItem(
                    value: loc.id,
                    child: Text(loc.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  );
                }),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedLocationId = val);
                }
              },
            ),
          ),
          const SizedBox(width: 12),

          // Status Filter (Requirement 6 & 10)
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedStatus,
              style: ThreadStockTheme.formText(),
              decoration: InputDecoration(
                labelText: 'Status',
                labelStyle: GoogleFonts.inter(fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: 'All', child: Text('All Statuses', style: TextStyle(fontSize: 13))),
                DropdownMenuItem(value: 'Damaged', child: Text('Damaged Only', style: TextStyle(fontSize: 13, color: Color(0xFFDC2626)))),
                DropdownMenuItem(value: 'Quarantined', child: Text('Quarantined Only', style: TextStyle(fontSize: 13, color: Color(0xFFD97706)))),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedStatus = val);
                }
              },
            ),
          ),
          const SizedBox(width: 12),

          // Search Bar
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search product, SKU, variant or reason...',
                hintStyle: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF9CA3AF)),
                prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF9CA3AF)),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                isDense: true,
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),
          if (_searchQuery.isNotEmpty || _selectedStatus != 'All' || _selectedLocationId != 'all') ...[
            const SizedBox(width: 10),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  _searchQuery = '';
                  _selectedStatus = 'All';
                  _selectedLocationId = 'all';
                });
              },
              icon: const Icon(Icons.clear_all_rounded, size: 16),
              label: const Text('Clear Filters'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF4B5563),
                textStyle: GoogleFonts.inter(fontSize: 12.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTrueEmptyState() {
    return Expanded(
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(40),
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFF0FDF4),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 48,
                  color: Color(0xFF16A34A),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'No damaged or quarantined stock',
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'All tracked inventory at this location is currently in normal condition.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              if (AuthorizationService.instance.can('inventory.adjust'))
                ElevatedButton.icon(
                  onPressed: _showRecordDamagedDialog,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Record Damaged Stock'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilteredEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 40,
              color: Color(0xFF9CA3AF),
            ),
            const SizedBox(height: 12),
            Text(
              'No records match your filters.',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF374151),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                setState(() {
                  _searchQuery = '';
                  _selectedStatus = 'All';
                  _selectedLocationId = 'all';
                });
              },
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Clear Filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainContent() {
    final filtered = _filteredRecords;

    if (filtered.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: _buildFilteredEmptyState(),
      );
    }

    // Auto-select first item if current selection not in filtered list
    final selectedItem = (_selectedRecord != null && filtered.any((r) => r.balanceId == _selectedRecord!.balanceId))
        ? _selectedRecord
        : filtered.first;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left Column: Main Inventory Table (Requirement 7 & 19)
        Expanded(
          flex: 65,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SingleChildScrollView(
                  child: DataTable(
                  columnSpacing: 28,
                  horizontalMargin: 16,
                  clipBehavior: Clip.none,
                  showCheckboxColumn: false,
                  headingRowColor: WidgetStateProperty.all(const Color(0xFFF9FAFB)),
                  headingTextStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF4B5563),
                  ),
                  dataRowMinHeight: 56,
                  dataRowMaxHeight: 64,
                  columns: const [
                    DataColumn(label: Flexible(child: Text('Product'))),
                    DataColumn(label: Flexible(child: Text('Variant'))),
                    DataColumn(label: Flexible(child: Text('SKU'))),
                    DataColumn(label: Flexible(child: Text('Location'))),
                    DataColumn(label: Flexible(child: Text('Qty'))),
                    DataColumn(label: Flexible(child: Text('Status'))),
                    DataColumn(label: Flexible(child: Text('Reason'))),
                    DataColumn(label: Flexible(child: Text('Reported'))),
                    DataColumn(label: Flexible(child: Text('Loss Value'))),
                    DataColumn(label: Flexible(child: Text('Actions'))),
                  ],
                  rows: filtered.map((record) {
                    final isSelected = selectedItem?.balanceId == record.balanceId;
                    return DataRow(
                      selected: isSelected,
                      onSelectChanged: (_) {
                        setState(() => _selectedRecord = record);
                      },
                      color: WidgetStateProperty.resolveWith<Color?>((states) {
                        if (isSelected) {
                          return const Color(0xFFFFFBEB);
                        }
                        return null;
                      }),
                      cells: [
                        DataCell(
                          Text.rich(
                            TextSpan(
                              text: record.productName,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF111827),
                              ),
                              children: [
                                TextSpan(
                                  text: '\n${record.category}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataCell(
                          Text(
                            record.variantTitle,
                            style: GoogleFonts.inter(fontSize: 12.5),
                          ),
                        ),
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              record.sku,
                              style: GoogleFonts.robotoMono(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF374151),
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            record.locationName,
                            style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF4B5563)),
                          ),
                        ),
                        DataCell(
                          Text(
                            record.damagedQty.toString(),
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: record.status == 'Damaged'
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFD97706),
                            ),
                          ),
                        ),
                        DataCell(
                          _buildStatusBadge(record.status),
                        ),
                        DataCell(
                          Tooltip(
                            message: record.reason,
                            child: Text(
                              record.reason,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF4B5563)),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            _formatDate(record.reportedOn),
                            style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF6B7280)),
                          ),
                        ),
                        DataCell(
                          Text(
                            _formatMinorCurrency(record.effectiveLossValueMinor),
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111827),
                            ),
                          ),
                        ),
                        DataCell(
                          PopupMenuButton<String>(
                            tooltip: 'Actions',
                            icon: const Icon(Icons.more_vert_rounded, size: 18),
                            onSelected: (action) {
                              if (action == 'restore') {
                                _handleRestoreSellable(record);
                              } else if (action == 'write_off') {
                                _handleWriteOff(record);
                              }
                            },
                            itemBuilder: (ctx) => [
                              PopupMenuItem(
                                value: 'restore',
                                child: Row(
                                  children: [
                                    const Icon(Icons.restore_from_trash_rounded, size: 16, color: Color(0xFF16A34A)),
                                    const SizedBox(width: 8),
                                    Text(
                                      record.status == 'Quarantined'
                                          ? 'Release from Quarantine'
                                          : 'Restore to Sellable',
                                      style: GoogleFonts.inter(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'write_off',
                                child: Row(
                                  children: [
                                    const Icon(Icons.delete_forever_rounded, size: 16, color: Color(0xFFDC2626)),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Write Off as Loss',
                                      style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFFDC2626)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),

        // Right Column: Product Inspector (Requirement 8 & 19)
        if (selectedItem != null)
          Expanded(
            flex: 35,
            child: _buildInspector(selectedItem),
          ),
      ],
    );
  }

  Widget _buildStatusBadge(String status) {
    final isDamaged = status.toLowerCase() == 'damaged';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isDamaged ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDamaged ? const Color(0xFFFECACA) : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDamaged ? Icons.broken_image_rounded : Icons.shield_rounded,
            size: 12,
            color: isDamaged ? const Color(0xFFDC2626) : const Color(0xFFD97706),
          ),
          const SizedBox(width: 4),
          Text(
            status,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDamaged ? const Color(0xFFDC2626) : const Color(0xFFD97706),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInspector(DamagedStockRecord item) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: item.status == 'Damaged' ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    item.status == 'Damaged' ? Icons.broken_image_outlined : Icons.shield_outlined,
                    size: 20,
                    color: item.status == 'Damaged' ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Damaged Item Inspector',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                        ),
                      ),
                      Text(
                        item.locationName,
                        style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFE5E7EB)),
            const SizedBox(height: 16),

            // Details List
            _buildInspectorRow('Product', item.productName, isBold: true),
            const SizedBox(height: 10),
            _buildInspectorRow('Variant', item.variantTitle),
            const SizedBox(height: 10),
            _buildInspectorRow('SKU', item.sku, isMono: true),
            const SizedBox(height: 10),
            _buildInspectorRow('Location', item.locationName),
            const SizedBox(height: 10),
            _buildInspectorRow('Affected Qty', '${item.damagedQty} units', isHighlight: true),
            const SizedBox(height: 10),
            _buildInspectorRow('Status', item.status),
            const SizedBox(height: 10),
            _buildInspectorRow('Reason', item.reason),
            const SizedBox(height: 10),
            _buildInspectorRow('Reported Date', _formatDate(item.reportedOn)),
            const SizedBox(height: 10),
            _buildInspectorRow('Reported By', item.reportedBy ?? 'Store Staff'),
            const SizedBox(height: 10),
            _buildInspectorRow('Unit Cost Basis', _formatMinorCurrency(item.effectiveUnitCostMinor)),
            const SizedBox(height: 10),
            _buildInspectorRow('Estimated Loss', _formatMinorCurrency(item.effectiveLossValueMinor), isLoss: true),
            if (item.notes != null && item.notes!.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildInspectorRow('Notes', item.notes!),
            ],

            const SizedBox(height: 20),
            const Divider(height: 1, color: Color(0xFFE5E7EB)),
            const SizedBox(height: 16),

            // Available Actions (Requirement 9)
            Text(
              'ACTIONS',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF6B7280),
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _handleRestoreSellable(item),
                    icon: const Icon(Icons.restore_from_trash_rounded, size: 15),
                    label: Text(
                      item.status == 'Quarantined' ? 'Release' : 'Restore Sellable',
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF16A34A),
                      side: const BorderSide(color: Color(0xFFBBF7D0)),
                      backgroundColor: const Color(0xFFF0FDF4),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _handleWriteOff(item),
                    icon: const Icon(Icons.delete_forever_rounded, size: 15),
                    label: const Text('Write Off', overflow: TextOverflow.ellipsis),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFECACA)),
                      backgroundColor: const Color(0xFFFEF2F2),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInspectorRow(
    String label,
    String value, {
    bool isBold = false,
    bool isMono = false,
    bool isHighlight = false,
    bool isLoss = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF6B7280)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: isMono
                ? GoogleFonts.robotoMono(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1F2937),
                  )
                : GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: (isBold || isHighlight || isLoss) ? FontWeight.w600 : FontWeight.w400,
                    color: isLoss
                        ? const Color(0xFFDC2626)
                        : (isHighlight ? const Color(0xFFD97706) : const Color(0xFF111827)),
                  ),
          ),
        ),
      ],
    );
  }
}
