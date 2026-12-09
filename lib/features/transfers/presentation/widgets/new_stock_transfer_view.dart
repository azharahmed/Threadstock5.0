import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../../settings/presentation/widgets/add_location_view.dart';
import '../../data/transfers_repository.dart';
import '../../data/pending_transfer_operation_store.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'new_transfer_parts/new_transfer_models.dart';
part 'new_transfer_parts/new_transfer_item_picker.dart';
part 'new_transfer_parts/new_transfer_persistence_and_banner.dart';
part 'new_transfer_parts/new_transfer_manifest_and_cards.dart';


class NewStockTransferView extends StatefulWidget {
  const NewStockTransferView({
    super.key,
    this.onSaveDraft,
    this.onShipTransfer,
    this.onAddLocation,
    this.onNavigateBack,
    this.transfersRepository,
    this.initialItems,
  });

  final VoidCallback? onSaveDraft;
  final VoidCallback? onShipTransfer;
  final VoidCallback? onAddLocation;
  final VoidCallback? onNavigateBack;
  final TransfersRepository? transfersRepository;
  final List<TransferManifestItem>? initialItems;

  @override
  State<NewStockTransferView> createState() => NewStockTransferViewState();
}

class NewStockTransferViewState extends State<NewStockTransferView> {
  void _updateState(VoidCallback fn) => setState(fn);
  TransfersRepository get _transfersRepo =>
      widget.transfersRepository ?? TransfersRepository.instance;
  final LocationRepository _locationRepository = LocationRepository();
  List<StockLocation> _locations = [];
  bool _isLoadingLocations = true;
  int _locationLoadGen = 0;
  int _revalidateStockGen = 0;
  int _contextGeneration = 0;
  VoidCallback? _onPickerContextInvalidated;

  @visibleForTesting
  void selectFromLocation(String newFrom) => _onFromLocationSelected(newFrom);

  @visibleForTesting
  int get contextGeneration => _contextGeneration;

  String _fromLocation = '';
  String _toLocation = '';
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _searchManifestController =
      TextEditingController();
  final List<TransferManifestItem> _items = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialItems != null) {
      _items.addAll(widget.initialItems!);
    }
    CurrentBusinessService.instance.addListener(_handleBusinessContextChanged);
    _loadLocations();
    _checkUnresolvedOperation();
  }


  List<StockLocation> get _activeLocations => _locations
      .where((l) => l.status.toLowerCase().trim() == 'active')
      .toList();


  @override
  void dispose() {
    _contextGeneration++;
    _onPickerContextInvalidated?.call();
    _onPickerContextInvalidated = null;
    CurrentBusinessService.instance
        .removeListener(_handleBusinessContextChanged);
    _notesController.dispose();
    _searchManifestController.dispose();
    super.dispose();
  }


  int get _totalStylesCount => _items.length;

  int get _attentionItemsCount =>
      _items.where((it) => it.needsAttention).length;


  @override
  Widget build(BuildContext context) {
    final hasDirtyState =
        _items.isNotEmpty || _notesController.text.trim().isNotEmpty;

    return PopScope(
      canPop: !_isSaving && !hasDirtyState,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_isSaving) return;
        final shouldDiscard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: const Text('Discard Unsaved Transfer?'),
            content: const Text(
              'You have unsaved transfer items. Discarding will lose all added lines.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Keep Editing'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Discard'),
              ),
            ],
          ),
        );
        if (shouldDiscard == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 980;
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header Row
                _buildHeader(),
                const SizedBox(height: 20),

                // Unresolved Operation / Recovery Banner
                _buildUnresolvedBanner(),

                // 2. Main Two-Column Layout (Left ~68%, Right ~32%)
                if (isWide) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Left Column
                      Expanded(
                        flex: 66,
                        child: Column(
                          children: [
                            _buildOriginDestinationCard(),
                            const SizedBox(height: 20),
                            _buildManifestCard(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      // Right Column
                      Expanded(
                        flex: 34,
                        child: Column(
                          children: [
                            _buildSummaryCard(),
                            const SizedBox(height: 20),
                            _buildAiInsightsCard(),
                            const SizedBox(height: 20),
                            _buildShippingApprovalCard(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                    _buildOriginDestinationCard(),
                    const SizedBox(height: 20),
                    _buildManifestCard(),
                    const SizedBox(height: 20),
                    _buildSummaryCard(),
                    const SizedBox(height: 20),
                    _buildAiInsightsCard(),
                    const SizedBox(height: 20),
                    _buildShippingApprovalCard(),
                  ],
                const SizedBox(height: 36),
              ],
            ),
          );
        },
      ),
    );
  }

  PendingTransferOperation? _unresolvedOp;
  bool _isReconciling = false;
  String? _reconciliationMessage;


  bool _isSaving = false;


  Future<void> _showAddItemDialog() async {
    final fromLoc = _locations
        .where((l) => l.name == _fromLocation)
        .firstOrNull;
    if (fromLoc == null || fromLoc.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a source location first.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final toLoc = _locations
        .where((l) => l.name == _toLocation)
        .firstOrNull;
    if (toLoc == null || toLoc.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a destination location first.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    bool isPickerClosed = false;
    StateSetter? activeDialogSetState;
    int activeFetchRequestId = 0;
    bool isFetchActive = false;

    bool isLoading = true;
    String? loadError;
    List<TransferPickableVariant> allVariants = [];
    TransferPickableVariant? selectedVariant;

    // Register context invalidation callback
    _onPickerContextInvalidated = () {
      activeFetchRequestId++; // Invalidate pending responses immediately
      isFetchActive = false;
      isLoading = false;
      allVariants = [];
      selectedVariant = null;
      loadError = 'Location context changed. Tap Retry to load inventory.';
      if (!isPickerClosed && mounted && activeDialogSetState != null) {
        activeDialogSetState!(() {});
      }
    };

    Future<void> fetchVariants({StateSetter? setDialogState}) async {
      // Prevent repeated retry requests while one is active
      if (isFetchActive) return;

      // Fail closed when the selected location or business is unavailable
      final currentBiz = CurrentBusinessService.instance.currentBusinessId;
      final currentFromLoc = _locations
          .where((l) => l.name == _fromLocation)
          .firstOrNull;

      if (currentBiz == null || currentBiz.isEmpty) {
        allVariants = [];
        selectedVariant = null;
        isLoading = false;
        isFetchActive = false;
        loadError = 'No active business tenant selected.';
        if (setDialogState != null) setDialogState(() {});
        return;
      }

      if (currentFromLoc == null || currentFromLoc.id.isEmpty) {
        allVariants = [];
        selectedVariant = null;
        isLoading = false;
        isFetchActive = false;
        loadError = 'Selected source location is no longer available.';
        if (setDialogState != null) setDialogState(() {});
        return;
      }

      if (currentFromLoc.businessId.isNotEmpty && currentFromLoc.businessId != currentBiz) {
        allVariants = [];
        selectedVariant = null;
        isLoading = false;
        isFetchActive = false;
        loadError = 'Selected location does not belong to active business tenant.';
        if (setDialogState != null) setDialogState(() {});
        return;
      }

      isFetchActive = true;
      isLoading = true;
      loadError = null;
      allVariants = []; // Clear stale visible results immediately on new attempt
      selectedVariant = null;
      if (setDialogState != null) setDialogState(() {});

      final reqId = ++activeFetchRequestId;
      final capturedContextGen = _contextGeneration;
      final capturedBiz = currentBiz;
      final capturedLocId = currentFromLoc.id;

      try {
        final variants = await _transfersRepo.getTransferPickableVariants(
          businessId: capturedBiz,
          sourceLocationId: capturedLocId,
        );

        // Verify that identity and widget/dialog lifecycle are still current before publishing success
        if (isPickerClosed || !mounted) return;
        if (reqId != activeFetchRequestId) return;
        if (_contextGeneration != capturedContextGen) return;
        if (CurrentBusinessService.instance.currentBusinessId != capturedBiz) return;
        final latestLoc = _locations.where((l) => l.name == _fromLocation).firstOrNull;
        if (latestLoc == null || latestLoc.id != capturedLocId) return;

        allVariants = variants;
        loadError = null;
      } catch (e) {
        // Verify that identity and widget/dialog lifecycle are still current before publishing error
        if (isPickerClosed || !mounted) return;
        if (reqId != activeFetchRequestId) return;
        if (_contextGeneration != capturedContextGen) return;
        if (CurrentBusinessService.instance.currentBusinessId != capturedBiz) return;
        final latestLoc = _locations.where((l) => l.name == _fromLocation).firstOrNull;
        if (latestLoc == null || latestLoc.id != capturedLocId) return;

        AppLogger.warn('NewStockTransferView', 'load transfer variants error: $e');
        if (e is StateError) {
          loadError = e.message;
        } else if (e is ArgumentError) {
          loadError = e.message?.toString() ?? 'Invalid location or tenant identifier';
        } else {
          loadError = 'Unable to load transferable inventory';
        }
        allVariants = [];
        selectedVariant = null;
      } finally {
        // Only the current active request may clear loading state and reset isFetchActive
        if (reqId == activeFetchRequestId && !isPickerClosed && mounted) {
          isFetchActive = false;
          isLoading = false;
          final updateFn = activeDialogSetState ?? setDialogState;
          if (updateFn != null) {
            updateFn(() {});
          }
        }
      }
    }

    unawaited(fetchVariants());

    if (!mounted) return;

    final searchController = TextEditingController();
    final searchFocusNode = FocusNode();
    final qtyFocusNode = FocusNode();
    final qtyController = TextEditingController(text: '1');
    String rawSearchQuery = '';
    String selectedFilter = 'All'; // 'All', 'In Stock', 'Low Stock'
    Timer? debounceTimer;
    int focusedIndex = 0;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              activeDialogSetState = setDialogState;
            List<TransferPickableVariant> getFilteredAndRankedVariants() {
              final q = rawSearchQuery.trim().toLowerCase();

              Iterable<TransferPickableVariant> items = allVariants;
              if (selectedFilter == 'In Stock') {
                items = items.where((v) => v.availableAtSource > 0);
              } else if (selectedFilter == 'Low Stock') {
                items = items.where(
                  (v) {
                    final threshold = v.lowStockThreshold ?? 10;
                    return v.availableAtSource > 0 &&
                        v.availableAtSource <= threshold;
                  },
                );
              }

              if (q.isEmpty) {
                return items.take(50).toList();
              }

              final scored = <MapEntry<TransferPickableVariant, int>>[];

              for (final v in items) {
                int score = 0;
                final barcodeMatch =
                    v.barcode != null && v.barcode!.toLowerCase() == q;
                final skuExact = v.sku.toLowerCase() == q;
                final prodSkuExact =
                    v.productSku != null && v.productSku!.toLowerCase() == q;

                if (barcodeMatch || skuExact || prodSkuExact) {
                  score += 1000;
                }

                if (v.barcode != null && v.barcode!.toLowerCase().contains(q)) {
                  score += 350;
                }
                if (v.sku.toLowerCase().contains(q)) score += 300;
                if (v.productSku != null &&
                    v.productSku!.toLowerCase().contains(q)) {
                  score += 200;
                }
                if (v.productName.toLowerCase().contains(q)) score += 180;
                if (v.color != null && v.color!.toLowerCase().contains(q)) {
                  score += 160;
                }
                if (v.size != null && v.size!.toLowerCase().contains(q)) {
                  score += 160;
                }
                if (v.tags.any((t) => t.toLowerCase().contains(q))) {
                  score += 140;
                }
                if (v.variantDisplay.toLowerCase().contains(q)) {
                  score += 120;
                }

                if (score > 0) {
                  if (v.availableAtSource > 0) score += 50;
                  scored.add(MapEntry(v, score));
                }
              }

              scored.sort((a, b) {
                final comp = b.value.compareTo(a.value);
                if (comp != 0) return comp;
                return a.key.productName.compareTo(b.key.productName);
              });

              return scored.map((e) => e.key).take(50).toList();
            }

            final visibleVariants = getFilteredAndRankedVariants();

            final existingManifestItem = selectedVariant == null
                ? null
                : _items
                      .where(
                        (it) =>
                            it.variantId == selectedVariant!.variantId ||
                            (it.sku.toLowerCase() ==
                                    selectedVariant!.sku.toLowerCase() &&
                                it.name.toLowerCase() ==
                                    selectedVariant!.productName.toLowerCase()),
                      )
                      .firstOrNull;

            final enteredQty = int.tryParse(qtyController.text.trim()) ?? 0;
            final isQtyValid =
                selectedVariant != null &&
                enteredQty > 0 &&
                enteredQty <= selectedVariant!.availableAtSource;

            void showScanDialog() {
              final scanInputController = TextEditingController();
              showDialog<void>(
                context: ctx,
                builder: (scanCtx) => AlertDialog(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Row(
                    children: [
                      const Icon(
                        Icons.qr_code_scanner_rounded,
                        color: Color(0xFFB45309),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Scan Barcode / SKU',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  content: TextField(
                    controller: scanInputController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Barcode or SKU',
                      hintText: 'Scan with hardware scanner or enter SKU...',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (scanned) {
                      Navigator.of(scanCtx).pop();
                      final trimmed = scanned.trim();
                      if (trimmed.isNotEmpty) {
                        searchController.text = trimmed;
                        setDialogState(() {
                          rawSearchQuery = trimmed;
                          final results = getFilteredAndRankedVariants();
                          final exact = results
                              .where(
                                (v) =>
                                    (v.barcode != null &&
                                        v.barcode!.toLowerCase() ==
                                            trimmed.toLowerCase()) ||
                                    v.sku.toLowerCase() ==
                                        trimmed.toLowerCase(),
                              )
                              .firstOrNull;
                          if (exact != null && exact.availableAtSource > 0) {
                            selectedVariant = exact;
                            final existing = _items
                                .where(
                                  (it) =>
                                      it.variantId == exact.variantId ||
                                      (it.sku.toLowerCase() ==
                                              exact.sku.toLowerCase() &&
                                          it.name.toLowerCase() ==
                                              exact.productName.toLowerCase()),
                                )
                                .firstOrNull;
                            qtyController.text = (existing != null)
                                ? existing.transferQty.toString()
                                : '1';
                          }
                        });
                      }
                    },
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(scanCtx).pop(),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        final trimmed = scanInputController.text.trim();
                        Navigator.of(scanCtx).pop();
                        if (trimmed.isNotEmpty) {
                          searchController.text = trimmed;
                          setDialogState(() {
                            rawSearchQuery = trimmed;
                            final results = getFilteredAndRankedVariants();
                            final exact = results
                                .where(
                                  (v) =>
                                      (v.barcode != null &&
                                          v.barcode!.toLowerCase() ==
                                              trimmed.toLowerCase()) ||
                                      v.sku.toLowerCase() ==
                                          trimmed.toLowerCase(),
                                )
                                .firstOrNull;
                            if (exact != null && exact.availableAtSource > 0) {
                              selectedVariant = exact;
                              final existing = _items
                                  .where(
                                    (it) =>
                                        it.variantId == exact.variantId ||
                                        (it.sku.toLowerCase() ==
                                                exact.sku.toLowerCase() &&
                                            it.name.toLowerCase() ==
                                                exact.productName
                                                    .toLowerCase()),
                                  )
                                  .firstOrNull;
                              qtyController.text = (existing != null)
                                  ? existing.transferQty.toString()
                                  : '1';
                            }
                          });
                        }
                      },
                      child: const Text('Search'),
                    ),
                  ],
                ),
              );
            }

            return KeyboardListener(
              focusNode: FocusNode(),
              onKeyEvent: (event) {
                if (event is KeyDownEvent) {
                  if (event.logicalKey == LogicalKeyboardKey.escape) {
                    Navigator.of(ctx).pop();
                  } else if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                      selectedVariant == null &&
                      visibleVariants.isNotEmpty) {
                    setDialogState(() {
                      focusedIndex = (focusedIndex + 1).clamp(
                        0,
                        visibleVariants.length - 1,
                      );
                    });
                  } else if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                      selectedVariant == null &&
                      visibleVariants.isNotEmpty) {
                    setDialogState(() {
                      focusedIndex = (focusedIndex - 1).clamp(
                        0,
                        visibleVariants.length - 1,
                      );
                    });
                  } else if (event.logicalKey == LogicalKeyboardKey.enter &&
                      selectedVariant == null &&
                      visibleVariants.isNotEmpty &&
                      focusedIndex < visibleVariants.length) {
                    final target = visibleVariants[focusedIndex];
                    if (target.availableAtSource > 0) {
                      setDialogState(() {
                        selectedVariant = target;
                        final existing = _items
                            .where(
                              (it) =>
                                  it.variantId == target.variantId ||
                                  (it.sku.toLowerCase() ==
                                          target.sku.toLowerCase() &&
                                      it.name.toLowerCase() ==
                                          target.productName.toLowerCase()),
                            )
                            .firstOrNull;
                        qtyController.text = (existing != null)
                            ? existing.transferQty.toString()
                            : '1';
                      });
                    }
                  }
                }
              },
              child: AlertDialog(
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
                        color: const Color(0xFFFBF4EB),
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
                            'Add Item to Transfer',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'From: $_fromLocation → To: $_toLocation',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: const Color(0xFF94A3B8),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 540,
                  height: 480,
                  child: selectedVariant == null
                      ? _buildPickerSearchList(
                          searchController: searchController,
                          searchFocusNode: searchFocusNode,
                          onSearchChanged: (val) {
                            debounceTimer?.cancel();
                            debounceTimer = Timer(
                              const Duration(milliseconds: 200),
                              () {
                                setDialogState(() {
                                  rawSearchQuery = val;
                                  focusedIndex = 0;
                                });
                              },
                            );
                          },
                          onScanTap: showScanDialog,
                          selectedFilter: selectedFilter,
                          onFilterChanged: (f) {
                            setDialogState(() {
                              selectedFilter = f;
                              focusedIndex = 0;
                            });
                          },
                          allVariantsCount: allVariants.length,
                          visibleVariants: visibleVariants,
                          focusedIndex: focusedIndex,
                          rawQuery: rawSearchQuery,
                          fromLocation: _fromLocation,
                          isLoading: isLoading,
                          loadError: loadError,
                          onRetry: () => fetchVariants(setDialogState: setDialogState),
                          hasTransferableStock: allVariants.any((v) => v.availableAtSource > 0),
                          onSelectVariant: (v) {
                            if (v.availableAtSource <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Cannot transfer out-of-stock item (${v.productName} — ${v.variantDisplay}).',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                              return;
                            }
                            setDialogState(() {
                              selectedVariant = v;
                              final existing = _items
                                  .where(
                                    (it) =>
                                        it.variantId == v.variantId ||
                                        (it.sku.toLowerCase() ==
                                                v.sku.toLowerCase() &&
                                            it.name.toLowerCase() ==
                                                v.productName.toLowerCase()),
                                  )
                                  .firstOrNull;
                              qtyController.text = (existing != null)
                                  ? existing.transferQty.toString()
                                  : '1';
                            });
                          },
                        )
                      : _buildPickerSelectedItemView(
                          selectedVariant: selectedVariant!,
                          existingItem: existingManifestItem,
                          qtyController: qtyController,
                          qtyFocusNode: qtyFocusNode,
                          fromLocation: _fromLocation,
                          enteredQty: enteredQty,
                          isQtyValid: isQtyValid,
                          onChangeItem: () {
                            setDialogState(() {
                              selectedVariant = null;
                            });
                          },
                          onQtyChanged: () {
                            setDialogState(() {});
                          },
                        ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(
                        color: const Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (selectedVariant != null) ...[
                    OutlinedButton(
                      onPressed: () {
                        setDialogState(() {
                          selectedVariant = null;
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF181513),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Change Item'),
                    ),
                    ElevatedButton(
                      onPressed: isQtyValid
                          ? () {
                              final variant = selectedVariant!;
                              setState(() {
                                final existingIndex = _items.indexWhere(
                                  (it) =>
                                      it.variantId == variant.variantId ||
                                      (it.sku.toLowerCase() ==
                                              variant.sku.toLowerCase() &&
                                          it.name.toLowerCase() ==
                                              variant.productName
                                                  .toLowerCase()),
                                );
                                if (existingIndex >= 0) {
                                  _items[existingIndex].transferQty =
                                      enteredQty;
                                  _items[existingIndex].srcAvailable =
                                      variant.availableAtSource;
                                  _items[existingIndex].unitCost =
                                      variant.unitCost;
                                } else {
                                  _items.add(
                                    TransferManifestItem(
                                      name: variant.productName,
                                      categoryVariant: variant.variantDisplay,
                                      sku: variant.sku,
                                      imagePath: variant.imageUrl ?? '',
                                      srcAvailable: variant.availableAtSource,
                                      transferQty: enteredQty,
                                      variantId: variant.variantId,
                                      productId: variant.productId,
                                      unitCost: variant.unitCost,
                                    ),
                                  );
                                }
                              });
                              Navigator.of(ctx).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    existingManifestItem != null
                                        ? 'Updated "${variant.productName} — ${variant.variantDisplay}" in manifest.'
                                        : 'Added "${variant.productName} — ${variant.variantDisplay}" to manifest.',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE2E8F0),
                        disabledForegroundColor: const Color(0xFF94A3B8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        existingManifestItem != null
                            ? 'Update Quantity'
                            : 'Add to Manifest',
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  } finally {
      isPickerClosed = true;
      _onPickerContextInvalidated = null;
      activeDialogSetState = null;
      debounceTimer?.cancel();
    }
  }


  Widget _buildStockPreviewRow(
    String label,
    String value, {
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF64748B),
            fontWeight: isBold ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF0F172A),
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }


}
