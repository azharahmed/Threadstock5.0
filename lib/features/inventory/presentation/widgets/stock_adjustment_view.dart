// ignore_for_file: deprecated_member_use
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/widgets/threadstock_dropdown.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../../data/inventory_repository.dart';
import '../../data/location_repository.dart';
import '../../data/pending_stock_operation_store.dart';
import '../../data/product_media_repository.dart';
import '../../data/product_repository.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_inventory_summary.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/models/stock_location.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum StockAdjustmentType { add, remove, correct }

enum StockAdjustmentLifecycleState {
  notSubmitted,
  submitting,
  confirmedPosted,
  confirmedRejected,
  outcomeUncertain,
  confirmedPreviouslyPosted,
}

typedef UnresolvedStockOperation = PendingStockOperation;

class StockAdjustmentView extends StatefulWidget {
  const StockAdjustmentView({
    super.key,
    this.onViewHistory,
    this.onAdjustStockCompleted,
    this.onSaveDraft,
    this.initialLocation = '',
    this.initialProductId,
    this.initialVariantId,
    this.initialLocationId,
    this.initialAdjustmentType,
    this.productRepository,
    this.locationRepository,
    this.inventoryRepository,
  });

  final VoidCallback? onViewHistory;
  final VoidCallback? onAdjustStockCompleted;
  final VoidCallback? onSaveDraft;
  final String initialLocation;
  final String? initialProductId;
  final String? initialVariantId;
  final String? initialLocationId;
  final StockAdjustmentType? initialAdjustmentType;
  final ProductRepository? productRepository;
  final LocationRepository? locationRepository;
  final InventoryRepository? inventoryRepository;

  @override
  State<StockAdjustmentView> createState() => StockAdjustmentViewState();
}

class StockAdjustmentViewState extends State<StockAdjustmentView> {
  late final ProductRepository _productRepo;
  late final LocationRepository _locationRepo;
  late final InventoryRepository _inventoryRepo;

  int _currentStep =
      1; // 1: Select Product, 2: Adjustment Details, 3: Review & Confirm
  StockAdjustmentType _adjustmentType = StockAdjustmentType.add;
  int _quantity = 0; // Starts unconfigured (not default +1)
  int _targetQuantity = 0;
  int _currentStock = 0;
  String? _selectedReason;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _refController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  Map<String, dynamic>? _successData;
  StockAdjustmentLifecycleState _lifecycleState =
      StockAdjustmentLifecycleState.notSubmitted;
  String? _activeOperationId;
  int _submissionGeneration = 0;

  static String _generateOperationId() {
    final random = Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  @visibleForTesting
  static void clearUnresolvedRegistryForTesting() {
    PendingStockOperationStore.clearForTesting();
  }

  @visibleForTesting
  static PendingStockOperation? getUnresolvedOperationForTesting(
    String businessId,
    String locationId,
    String variantId,
  ) {
    final list = PendingStockOperationStore.instance.getUnresolvedForVariant(
      businessId: businessId,
      userId: AuthService.instance.currentUser?.id ?? 'local_user',
      locationId: locationId,
      variantId: variantId,
    );
    return list.isNotEmpty ? list.first : null;
  }

  PendingStockOperation? get currentPendingUnresolved {
    if (_selectedLocation == null || _selectedVariant == null) return null;
    final bId = CurrentBusinessService.instance.currentBusinessId ?? 'default';
    final uId = AuthService.instance.currentUser?.id ?? 'local_user';
    final list = PendingStockOperationStore.instance.getUnresolvedForVariant(
      businessId: bId,
      userId: uId,
      locationId: _selectedLocation!.id,
      variantId: _selectedVariant!.id,
    );
    return list.isNotEmpty ? list.first : null;
  }

  @visibleForTesting
  String? get activeOperationId => _activeOperationId;

  @visibleForTesting
  StockAdjustmentLifecycleState get lifecycleState => _lifecycleState;

  @visibleForTesting
  bool get isSubmitting => _isSubmitting;

  @visibleForTesting
  void setSimulatedReplayForTesting({
    required int operationPrev,
    required int operationPosted,
    required int currentLive,
    required int delta,
    required String operationId,
  }) {
    setState(() {
      _lifecycleState = StockAdjustmentLifecycleState.confirmedPreviouslyPosted;
      _currentStock = currentLive;
      _successData = {
        'variant': _formatVariantTitle(_selectedVariant),
        'sku': _selectedVariant?.sku ?? '',
        'from': operationPrev,
        'to': operationPosted,
        'currentLive': currentLive,
        'delta': delta,
        'isReplay': true,
        'operationId': operationId,
      };
      _activeOperationId = null;
    });
  }

  @visibleForTesting
  void setSimulatedTimeoutForTesting(String opId) {
    setState(() {
      _activeOperationId = opId;
      _lifecycleState = StockAdjustmentLifecycleState.outcomeUncertain;
      _errorMessage =
          'Connection timed out while processing adjustment. The outcome is uncertain. You can safely retry with the same operation identity.';
    });
  }

  List<StockLocation> _locations = [];
  List<Product> _products = [];
  Map<String, ProductInventorySummary> _summaries = {};
  List<ProductVariant> _variants = [];
  final Map<String, int> _variantStockMap = {};
  bool _isBalanceLoading = false;
  String? _balanceFetchError;
  Map<String, Map<String, int>> _crossLocationStockMap = {};

  StockLocation? _selectedLocation;
  Product? _selectedProduct;
  ProductVariant? _selectedVariant;

  // Context-aware canonical reasons
  static const List<String> _addReasons = [
    'Restock',
    'Opening Stock',
    'Customer Return',
    'Correction',
    'Transfer In',
    'Other',
  ];

  static const List<String> _removeReasons = [
    'Shrinkage',
    'Damage',
    'Correction',
    'Transfer Out',
    'Write-off',
    'Other',
  ];

  static const List<String> _correctReasons = [
    'Audit Discrepancy',
    'Found during Audit',
    'Clerical Adjustment',
    'Damage',
    'Other',
  ];

  List<String> get _currentReasons {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return _addReasons;
      case StockAdjustmentType.remove:
        return _removeReasons;
      case StockAdjustmentType.correct:
        return _correctReasons;
    }
  }

  @override
  void initState() {
    super.initState();
    _productRepo = widget.productRepository ?? ProductRepository();
    _locationRepo = widget.locationRepository ?? LocationRepository();
    _inventoryRepo = widget.inventoryRepository ?? InventoryRepository();

    if (widget.initialAdjustmentType != null) {
      _adjustmentType = widget.initialAdjustmentType!;
    }
    _selectedReason = _currentReasons.first;
    _initializeData();
  }

  @override
  void didUpdateWidget(StockAdjustmentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.inventoryRepository != oldWidget.inventoryRepository) {
      _inventoryRepo = widget.inventoryRepository ?? InventoryRepository();
      _refreshBalance();
    }
    if (widget.initialLocationId != null &&
        widget.initialLocationId != oldWidget.initialLocationId &&
        widget.initialLocationId != 'all' &&
        widget.initialLocationId != 'All Locations' &&
        widget.initialLocationId != 'none') {
      final newLoc =
          _locations.where((l) => l.id == widget.initialLocationId).firstOrNull;
      if (newLoc != null && newLoc.id != _selectedLocation?.id) {
        _onLocationChanged(newLoc);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _quantityController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _initializeData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      var locs = await _locationRepo.getLocations();
      final prods = await _productRepo.getProducts();

      if (locs.isEmpty && widget.initialProductId != null) {
        try {
          final p = await _productRepo.getProduct(widget.initialProductId!);
          if (p != null) {
            locs = await _locationRepo.getLocations(businessId: p.businessId);
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('StockAdjustmentView', 'Handled exception in _initializeData', error, stackTrace);
        }
      }

      _locations = locs;
      _products = prods.where((p) => p.status == 'active').toList();

      // Authoritative location resolution:
      // Stock adjustment is ALWAYS scoped to one concrete location.
      // 1. If caller provided a valid initialLocationId, use it.
      // 2. If caller provided a valid initialLocation name, use it.
      // 3. Otherwise use the application's current operational location (CurrentBusinessService).
      // 4. Fallback to the first location in _locations.
      // 'all', 'All Locations', and 'none' are NEVER valid adjustment locations.
      if (_locations.isNotEmpty) {
        StockLocation? matchedLoc;
        if (widget.initialLocationId != null &&
            widget.initialLocationId!.isNotEmpty &&
            widget.initialLocationId != 'all' &&
            widget.initialLocationId != 'All Locations' &&
            widget.initialLocationId != 'none') {
          matchedLoc = _locations
              .where((l) => l.id == widget.initialLocationId)
              .firstOrNull;
        }

        if (matchedLoc == null &&
            widget.initialLocation.isNotEmpty &&
            widget.initialLocation != 'all' &&
            widget.initialLocation != 'All Locations' &&
            widget.initialLocation != 'none') {
          matchedLoc = _locations
              .where((l) => l.name == widget.initialLocation)
              .firstOrNull;
        }

        if (matchedLoc == null) {
          final curLoc = CurrentBusinessService.instance.currentLocationId;
          final curInvLoc =
              CurrentBusinessService.instance.currentInventoryLocationId;
          final activeAppLocId =
              (curLoc != null && curLoc != 'all' && curLoc != 'none')
                  ? curLoc
                  : ((curInvLoc != 'all' && curInvLoc != 'none')
                      ? curInvLoc
                      : null);

          if (activeAppLocId != null) {
            matchedLoc =
                _locations.where((l) => l.id == activeAppLocId).firstOrNull;
          }
        }

        _selectedLocation = matchedLoc ?? _locations.first;
      } else {
        _selectedLocation = null;
      }

      // Load inventory summaries strictly scoped to the authoritative adjustment location
      try {
        _summaries = await _inventoryRepo.getProductInventorySummaries(
          locationId: _selectedLocation?.id,
        );
      } catch (e) {
        _balanceFetchError = 'Unable to load stock';
      }

      // Handle product preselection
      if (widget.initialProductId != null) {
        Product? prod;
        try {
          prod = await _productRepo.getProduct(widget.initialProductId!);
        } catch (error, stackTrace) {
          AppLogger.swallowed('StockAdjustmentView', 'Handled exception in operation', error, stackTrace);
        }

        if (prod != null) {
          if (!_products.any((p) => p.id == prod!.id)) {
            _products.insert(0, prod);
          }
          _selectedProduct = prod;
        } else if (_products.isNotEmpty) {
          _selectedProduct = _products.firstWhere(
            (p) => p.id == widget.initialProductId,
            orElse: () => _products.first,
          );
        }
      } else if (_products.isNotEmpty) {
        _selectedProduct = _products.first;
      }

      if (_selectedProduct != null) {
        await _loadVariantsForProduct(
          _selectedProduct!.id,
          targetVariantId: widget.initialVariantId,
        );
      }

      await _refreshBalance();

      if (mounted) {
        setState(() => _isLoading = false);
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

  Future<void> _onLocationChanged(StockLocation newLoc) async {
    if (_selectedLocation?.id == newLoc.id) return;

    setState(() {
      _selectedLocation = newLoc;
      _activeOperationId = null;
      _isBalanceLoading = true;
      _balanceFetchError = null;
      _currentStock = 0;
      _targetQuantity = 0;
    });

    try {
      final newSummaries = await _inventoryRepo.getProductInventorySummaries(
        locationId: newLoc.id,
      );

      if (_selectedProduct != null) {
        await _loadVariantsForProduct(
          _selectedProduct!.id,
          targetVariantId: _selectedVariant?.id,
        );
      }

      await _refreshBalance();

      if (mounted) {
        setState(() {
          _summaries = newSummaries;
          _isBalanceLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBalanceLoading = false;
          _balanceFetchError = 'Unable to load stock';
          _errorMessage = 'Unable to load stock for ${newLoc.name}';
        });
      }
      debugPrint('[StockAdjustmentView] Error switching location: $e');
    }
  }

  Future<void> _loadVariantsForProduct(
    String productId, {
    String? targetVariantId,
  }) async {
    final vars = await _productRepo.getProductVariants(productId);
    _variants = vars;
    _variantStockMap.clear();

    if (_variants.isNotEmpty) {
      if (targetVariantId != null) {
        _selectedVariant = _variants.firstWhere(
          (v) => v.id == targetVariantId,
          orElse: () => _variants.first,
        );
      } else {
        _selectedVariant = _variants.first;
      }

      // Fetch balances for each variant at authoritative selected location
      for (final v in _variants) {
        try {
          final bal = await _inventoryRepo.getVariantBalances(
            variantId: v.id,
            locationId: _selectedLocation?.id,
            throwOnError: true,
          );
          _variantStockMap[v.id] = bal['available'] ?? 0;
        } catch (e) {
          _variantStockMap[v.id] = 0;
          _balanceFetchError = 'Unable to load stock';
        }
      }

      // Load cross-location stock information
      try {
        _crossLocationStockMap = await _inventoryRepo.getCrossLocationStock(
          productId: productId,
        );
      } catch (error, stackTrace) {
        AppLogger.swallowed('StockAdjustmentView', 'Handled exception in operation', error, stackTrace);
      }
    } else {
      _selectedVariant = null;
    }
  }

  Future<void> _refreshBalance() async {
    if (_selectedVariant == null || _selectedLocation == null) {
      _currentStock = 0;
      _targetQuantity = 0;
      return;
    }
    setState(() {
      _isBalanceLoading = true;
      _balanceFetchError = null;
    });
    try {
      final balances = await _inventoryRepo.getVariantBalances(
        variantId: _selectedVariant!.id,
        locationId: _selectedLocation!.id,
        throwOnError: true,
      );
      if (mounted) {
        setState(() {
          _isBalanceLoading = false;
          _currentStock = balances['available'] ?? 0;
          _variantStockMap[_selectedVariant!.id] = _currentStock;
          if (_adjustmentType == StockAdjustmentType.correct &&
              _targetQuantity == 0) {
            _targetQuantity = _currentStock;
            _quantityController.text = '$_targetQuantity';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBalanceLoading = false;
          _balanceFetchError = 'Unable to load stock';
        });
      }
      debugPrint('[StockAdjustmentView] Error refreshing balance: $e');
    }
  }

  String? get _crossLocationStockText {
    if (_selectedProduct == null || _selectedLocation == null) return null;
    final productCross = _crossLocationStockMap[_selectedProduct!.id];
    if (productCross == null || productCross.isEmpty) return null;

    final otherLocEntries = productCross.entries
        .where((e) => e.key != _selectedLocation!.id && e.value > 0)
        .toList();
    if (otherLocEntries.isEmpty) return null;

    final parts = otherLocEntries.map((e) {
      final loc = _locations.where((l) => l.id == e.key).firstOrNull;
      final name = loc?.name ?? 'Other location';
      return '$name — ${e.value} units';
    }).toList();

    return parts.join(', ');
  }

  Future<void> _onProductSelected(Product product) async {
    setState(() {
      _selectedProduct = product;
      _selectedVariant = null;
      _activeOperationId = null;
      _variants = [];
      _isLoading = true;
      _errorMessage = null;
      _successData = null;
    });

    try {
      await _loadVariantsForProduct(product.id);
      await _refreshBalance();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  int get _delta {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return _quantity;
      case StockAdjustmentType.remove:
        return -_quantity;
      case StockAdjustmentType.correct:
        return _targetQuantity - _currentStock;
    }
  }

  int get _expectedStock {
    switch (_adjustmentType) {
      case StockAdjustmentType.add:
        return _currentStock + _quantity;
      case StockAdjustmentType.remove:
        return max(0, _currentStock - _quantity);
      case StockAdjustmentType.correct:
        return max(0, _targetQuantity);
    }
  }

  bool get _isRemoveExceedingStock =>
      _adjustmentType == StockAdjustmentType.remove &&
      _quantity > _currentStock;

  bool get _isFormValid {
    if (_isBalanceLoading || _balanceFetchError != null) {
      return false;
    }
    if (_selectedProduct == null ||
        _selectedVariant == null ||
        _selectedLocation == null) {
      return false;
    }
    if (_adjustmentType == StockAdjustmentType.correct) {
      if (_targetQuantity < 0) return false;
      if (_delta == 0) return false;
    } else {
      if (_quantity <= 0) return false;
      if (_isRemoveExceedingStock) return false;
    }
    if (_selectedReason == null || _selectedReason!.trim().isEmpty) {
      return false;
    }
    return true;
  }

  List<Product> get _filteredProducts {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return _products;
    return _products.where((p) {
      final nameMatches = p.name.toLowerCase().contains(q);
      final summary = _summaries[p.id];
      final skuMatches =
          summary?.variants.any(
            (v) =>
                v.sku.toLowerCase().contains(q) ||
                (v.barcode != null && v.barcode!.toLowerCase().contains(q)),
          ) ??
          false;
      return nameMatches || skuMatches;
    }).toList();
  }

  String _formatVariantTitle(ProductVariant? v) {
    if (v == null) return '—';
    final parts = [
      if (v.color != null && v.color!.trim().isNotEmpty) v.color!.trim(),
      if (v.size != null && v.size!.trim().isNotEmpty) v.size!.trim(),
      if (v.material != null && v.material!.trim().isNotEmpty)
        v.material!.trim(),
    ];
    if (parts.isNotEmpty) {
      return parts.join(' / ');
    }
    return 'Default Variant';
  }

  String _formatErrorMessage(dynamic error) {
    final str = error.toString().toLowerCase();
    if (str.contains('permission') ||
        str.contains('denied') ||
        str.contains('inventory.adjust')) {
      return 'Permission denied: You do not have permission to adjust inventory.';
    }
    if (str.contains('insufficient') ||
        str.contains('below zero') ||
        str.contains('cannot decrease') ||
        str.contains('cannot reduce')) {
      return 'Insufficient stock: Available balance cannot fall below zero.';
    }
    if (str.contains('variant') &&
        (str.contains('not found') || str.contains('unavailable'))) {
      return 'Variant is unavailable: The selected product variant could not be found.';
    }
    if (str.contains('location') &&
        (str.contains('invalid') || str.contains('not found'))) {
      return 'Location is invalid: Please select an active stock location.';
    }
    if (str.contains('expected_current_qty') ||
        str.contains('concurrency') ||
        str.contains('changed') ||
        str.contains('pt409')) {
      return 'Stock changed concurrently while you were editing. Please review the latest quantity.';
    }
    if (str.contains('idempotency conflict')) {
      return 'Operation conflict: This adjustment operation ID was already executed with different parameters.';
    }
    return error
        .toString()
        .replaceAll('Exception: ', '')
        .replaceAll('StateError: ', '');
  }

  Future<void> _performStockAdjustment() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      setState(() {
        _errorMessage =
            'Permission denied: You do not have inventory.adjust permission.';
      });
      return;
    }

    if (!_isFormValid) {
      setState(() {
        _errorMessage =
            'Please complete all required fields before confirming.';
      });
      return;
    }

    final currentBizId = CurrentBusinessService.instance.currentBusinessId;
    final bId = currentBizId ?? 'default';
    final uId = AuthService.instance.currentUser?.id ?? 'local_user';
    final locId = _selectedLocation!.id;
    final varId = _selectedVariant!.id;
    final delta = _delta;
    final previousStock = _currentStock;
    final variantTitle = _formatVariantTitle(_selectedVariant);
    final reason = _selectedReason!;
    final notes = _notesController.text.trim().isNotEmpty
        ? _notesController.text.trim()
        : null;
    final ref = _refController.text.trim().isNotEmpty
        ? _refController.text.trim()
        : null;
    final adjType = _adjustmentType.name;

    // Check if there is an exact matching unresolved operation in durable store
    final pendingOp = PendingStockOperationStore.instance.findMatchingExactIntent(
      businessId: bId,
      userId: uId,
      locationId: locId,
      variantId: varId,
      delta: delta,
      reason: reason,
      referenceId: ref,
      notes: notes,
      adjustmentType: adjType,
    );

    if (pendingOp != null) {
      // Re-use the pending operation's UUID so PostgreSQL recognizes it idempotently!
      _activeOperationId = pendingOp.operationId;
    } else {
      _activeOperationId ??= _generateOperationId();
    }
    final operationId = _activeOperationId!;
    final dispatchedOpId = operationId;
    final dispatchedBusinessId = currentBizId;
    final dispatchedUserId = uId;
    final requestGeneration = ++_submissionGeneration;

    // 1. PERSIST IN-FLIGHT RECORD TO DURABLE STORE BEFORE DISPATCH (Check 1 requirement 1)
    try {
      await PendingStockOperationStore.instance.recordInFlight(
        PendingStockOperation(
          operationId: dispatchedOpId,
          businessId: bId,
          userId: dispatchedUserId,
          locationId: locId,
          variantId: varId,
          sku: _selectedVariant?.sku,
          productName: _selectedProduct?.name,
          variantTitle: variantTitle,
          quantityDelta: delta,
          expectedCurrentQty: previousStock,
          reason: reason,
          adjustmentType: adjType,
          referenceId: ref,
          notes: notes,
          dispatchedAt: DateTime.now(),
          status: 'in_flight',
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _lifecycleState = StockAdjustmentLifecycleState.notSubmitted;
          _errorMessage =
              'Pre-dispatch persistence failure: Unable to record operation to local durable storage ($e). Adjustment aborted for safety.';
        });
      }
      return;
    }

    setState(() {
      _isSubmitting = true;
      _lifecycleState = StockAdjustmentLifecycleState.submitting;
      _errorMessage = null;
    });

    try {
      final res = await _inventoryRepo.adjustStock(
        locationId: locId,
        variantId: varId,
        quantityDelta: delta,
        expectedCurrentQty: previousStock,
        reason: reason,
        notes: notes,
        referenceId: ref,
        idempotencyKey: operationId,
      );

      final isReplay = res['idempotent_replay'] == true;
      final currentLiveStock = res['current_available_qty'] ??
          res['balance_after'] ??
          _expectedStock;
      final operationPostedStock =
          res['operation_posted_qty'] ?? res['new_qty'] ?? currentLiveStock;
      final operationPrevStock = res['operation_previous_qty'] ??
          res['previous_qty'] ??
          previousStock;

      // 2. ALWAYS MARK RESOLVED IN DURABLE STORE FIRST (Survives navigation, disposal, and app restart)
      await PendingStockOperationStore.instance.markResolved(
        dispatchedOpId,
        isReplay: isReplay,
        details:
            'Delta: $delta, Stock: $operationPrevStock → $operationPostedStock (Live: $currentLiveStock)',
      );

      // 3. HARDENED ASYNC GENERATION & CONTEXT GUARD (Check 4)
      if (!mounted) return;
      if (_submissionGeneration != requestGeneration) return;
      if (_activeOperationId != dispatchedOpId) return;
      if (CurrentBusinessService.instance.currentBusinessId !=
          dispatchedBusinessId) {
        return;
      }
      if ((AuthService.instance.currentUser?.id ?? 'local_user') !=
          dispatchedUserId) {
        return;
      }

      setState(() {
        _lifecycleState = isReplay
            ? StockAdjustmentLifecycleState.confirmedPreviouslyPosted
            : StockAdjustmentLifecycleState.confirmedPosted;
        _currentStock = currentLiveStock;
        _variantStockMap[_selectedVariant!.id] = currentLiveStock;
        _successData = {
          'variant': variantTitle,
          'sku': _selectedVariant?.sku ?? '',
          'from': operationPrevStock,
          'to': operationPostedStock,
          'currentLive': currentLiveStock,
          'delta': delta,
          'isReplay': isReplay,
          'operationId': operationId,
        };
        // Reset activeOperationId on confirmed completion so next operation is fresh
        _activeOperationId = null;
      });

      // Trigger immediate live updates across the application
      widget.onAdjustStockCompleted?.call();

      final String message;
      if (isReplay) {
        if (currentLiveStock != operationPostedStock) {
          message =
              'Operation was previously posted ($operationPrevStock → $operationPostedStock units). Current stock has since moved to $currentLiveStock units.';
        } else {
          message =
              'Operation was previously posted (Idempotent replay: $operationPostedStock units).';
        }
      } else {
        message =
            'Stock updated successfully: $variantTitle ($previousStock → $currentLiveStock units)';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isReplay
                    ? Icons.info_outline_rounded
                    : Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor:
              isReplay ? const Color(0xFF1E40AF) : const Color(0xFF16A34A),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      );
    } catch (e) {
      final str = e.toString().toLowerCase();
      final isTimeout = str.contains('timeout') ||
          str.contains('504') ||
          str.contains('network') ||
          str.contains('socket') ||
          str.contains('connection');

      if (isTimeout) {
        // Mark as outcome_uncertain in durable store on disk
        await PendingStockOperationStore.instance.markUncertain(
          dispatchedOpId,
          error: e.toString(),
        );
      } else {
        // Mark as definitely_rejected in durable store on disk
        await PendingStockOperationStore.instance.markRejected(
          dispatchedOpId,
          error: e.toString(),
        );
      }

      // Hardened UI guard (Check 4)
      if (mounted &&
          _submissionGeneration == requestGeneration &&
          _activeOperationId == dispatchedOpId &&
          CurrentBusinessService.instance.currentBusinessId ==
              dispatchedBusinessId &&
          (AuthService.instance.currentUser?.id ?? 'local_user') ==
              dispatchedUserId) {
        setState(() {
          if (isTimeout) {
            _lifecycleState = StockAdjustmentLifecycleState.outcomeUncertain;
            _errorMessage =
                'Connection timed out while processing adjustment. The outcome is uncertain. You can safely retry with the same operation identity.';
          } else {
            _lifecycleState = StockAdjustmentLifecycleState.confirmedRejected;
            _errorMessage = _formatErrorMessage(e);
            _activeOperationId = null;
          }
        });
      }
    } finally {
      if (mounted && _submissionGeneration == requestGeneration) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _confirmAbandonUnresolvedOperation({
    required VoidCallback onConfirmed,
  }) async {
    final opId = _activeOperationId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
            const SizedBox(width: 10),
            Text(
              'Unresolved Stock Operation',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: Text(
          'A stock adjustment was previously dispatched (ID: ${opId != null && opId.length >= 8 ? opId.substring(0, 8) : opId}...), but server confirmation timed out. '
          'ThreadStock securely preserves this operation in durable local storage so that retrying or resubmitting will check its status and prevent duplicate stock movements.\n\n'
          'Are you sure you want to leave or reset this view?',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF4B5563),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Keep Operation',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Abandon Operation'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      if (opId != null) {
        await PendingStockOperationStore.instance.markUncertain(opId);
      }
      setState(() {
        _activeOperationId = null;
        _lifecycleState = StockAdjustmentLifecycleState.notSubmitted;
        _errorMessage = null;
      });
      onConfirmed();
    }
  }

  Widget _buildPendingUnresolvedBanner() {
    final pending = currentPendingUnresolved;
    if (pending == null) return const SizedBox.shrink();

    final deltaStr = pending.quantityDelta > 0
        ? '+${pending.quantityDelta}'
        : '${pending.quantityDelta}';
    final idShort = pending.operationId.length >= 8
        ? pending.operationId.substring(0, 8)
        : pending.operationId;

    return Container(
      key: const ValueKey('pending_unresolved_banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Color(0xFFD97706), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Unresolved Operation Pending ($idShort... for $deltaStr units). Server outcome uncertain.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'This stock movement may already have posted. ThreadStock securely preserves this operation identity to prevent duplicate adjustments.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            key: const ValueKey('resolve_pending_operation_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () {
              setState(() {
                _quantity = pending.quantityDelta.abs();
                _quantityController.text = _quantity.toString();
                _selectedReason = pending.reason;
                _notesController.text = pending.notes ?? '';
                _refController.text = pending.referenceId ?? '';
                _activeOperationId = pending.operationId;
                _currentStep = 3;
                _lifecycleState = StockAdjustmentLifecycleState.outcomeUncertain;
              });
            },
            child: const Text('Resolve Pending Operation'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(60),
          child: CircularProgressIndicator(color: Color(0xFF865D36)),
        ),
      );
    }

    return PopScope(
      canPop:
          _lifecycleState != StockAdjustmentLifecycleState.outcomeUncertain &&
          !_isSubmitting,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _confirmAbandonUnresolvedOperation(
            onConfirmed: () {
              Navigator.of(context).pop();
            },
          );
        }
      },
      child: Material(
        color: const Color(0xFFFAF8F5),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Top Header
              _buildHeader(),
              const SizedBox(height: 20),

              // Pending Unresolved Operation Safeguard Banner
              _buildPendingUnresolvedBanner(),

              // 2. Step Wizard
              _buildStepWizard(),
              const SizedBox(height: 24),

              // Error banner if any
              if (_errorMessage != null) ...[
                _buildErrorBanner(),
                const SizedBox(height: 16),
              ],

            // Success state banner if just adjusted
            if (_successData != null) ...[
              _buildSuccessBanner(),
              const SizedBox(height: 16),
            ],

            // 3. Responsive 2-Column Section
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1020;

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 65, child: _buildAdjustmentFormCard()),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 35,
                        child: Column(
                          children: [
                            _buildSummaryCard(),
                            const SizedBox(height: 18),
                            _buildAuditNote(),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  children: [
                    _buildAdjustmentFormCard(),
                    const SizedBox(height: 24),
                    _buildSummaryCard(),
                    const SizedBox(height: 18),
                    _buildAuditNote(),
                  ],
                );
              },
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    ),
  );
  }

  Widget _buildHeaderLocationSelector() {
    if (_locations.isEmpty || _selectedLocation == null) {
      return const SizedBox.shrink();
    }
    final validLocs = _locations
        .where(
          (loc) =>
              loc.id != 'all' &&
              loc.id != 'none' &&
              loc.name != 'All Locations',
        )
        .toList();
    if (validLocs.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: ThreadStockDropdown<String>(
        key: const ValueKey('adjustment_location_dropdown'),
        value: _selectedLocation!.id,
        isBorderless: true,
        prefixIcon: Icons.storefront_outlined,
        menuWidth: 220,
        triggerLabel: (item) => 'Adjustment Location: ${item.title}',
        items: validLocs
            .map(
              (loc) => ThreadStockDropdownItem<String>(
                value: loc.id,
                title: loc.name,
                subtitle: loc.city,
                icon: Icons.storefront_outlined,
              ),
            )
            .toList(),
        onChanged: (locId) {
          if (_lifecycleState == StockAdjustmentLifecycleState.outcomeUncertain) {
            _confirmAbandonUnresolvedOperation(
              onConfirmed: () {
                final loc = _locations.where((l) => l.id == locId).firstOrNull;
                if (loc != null) {
                  _onLocationChanged(loc);
                }
              },
            );
            return;
          }
          final loc = _locations.where((l) => l.id == locId).firstOrNull;
          if (loc != null) {
            _onLocationChanged(loc);
          }
        },
      ),
    );
  }

  // 1. Top Header
  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 650;
        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Stock Adjustment',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Update inventory balances and track stock movements.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildHeaderLocationSelector(),
                  ThreadStockTooltip.fromKey(
                    TooltipKey.stockHistory,
                    child: OutlinedButton.icon(
                      onPressed: widget.onViewHistory,
                      icon: const Icon(Icons.access_time_rounded, size: 15),
                      label: const Text('View Adjustment History'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF374151),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stock Adjustment',
                    style: GoogleFonts.inter(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Update inventory balances, track stock movements, and record shrinkage accurately.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeaderLocationSelector(),
                const SizedBox(width: 10),
                ThreadStockTooltip.fromKey(
                  TooltipKey.stockHistory,
                  child: OutlinedButton.icon(
                    onPressed: widget.onViewHistory,
                    icon: const Icon(Icons.access_time_rounded, size: 16),
                    label: const Text('View Adjustment History'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  // 2. Step Wizard
  Widget _buildStepWizard() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildStepItem(1, 'Select Product'),
              _buildStepConnector(1),
              _buildStepItem(2, 'Adjustment Details'),
              _buildStepConnector(2),
              _buildStepItem(3, 'Review & Confirm'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepItem(int step, String title) {
    final isActive = _currentStep == step;
    final isDone = _currentStep > step;

    return InkWell(
      onTap: isDone
          ? () {
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) {
                _confirmAbandonUnresolvedOperation(
                  onConfirmed: () => setState(() => _currentStep = step),
                );
              } else {
                setState(() => _currentStep = step);
              }
            }
          : null,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF865D36)
                    : isDone
                    ? const Color(0xFFFBF4EB)
                    : const Color(0xFFF3F4F6),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isActive
                      ? const Color(0xFF865D36)
                      : isDone
                      ? const Color(0xFF865D36)
                      : const Color(0xFFD1D5DB),
                  width: 1.2,
                ),
              ),
              alignment: Alignment.center,
              child: isDone
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Color(0xFF865D36),
                    )
                  : Text(
                      '$step',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isActive
                            ? Colors.white
                            : const Color(0xFF6B7280),
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: isActive
                    ? FontWeight.w700
                    : (isDone ? FontWeight.w600 : FontWeight.w500),
                color: isActive
                    ? const Color(0xFF181513)
                    : isDone
                    ? const Color(0xFF4B5563)
                    : const Color(0xFF9CA3AF),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepConnector(int afterStep) {
    final isDone = _currentStep > afterStep;
    return Container(
      width: 24,
      height: 1.5,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: isDone ? const Color(0xFF865D36) : const Color(0xFFE5E7EB),
    );
  }

  Widget _buildErrorBanner() {
    final isUncertain =
        _lifecycleState == StockAdjustmentLifecycleState.outcomeUncertain;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: isUncertain ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              isUncertain ? const Color(0xFFFDE68A) : const Color(0xFFFCA5A5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isUncertain
                ? Icons.warning_amber_rounded
                : Icons.error_outline_rounded,
            size: 18,
            color:
                isUncertain ? const Color(0xFFD97706) : const Color(0xFFDC2626),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage!,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: isUncertain
                    ? const Color(0xFF92400E)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
          if (isUncertain) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: _isSubmitting ? null : _performStockAdjustment,
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Retry / Check Status',
                style: GoogleFonts.inter(
                    fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          IconButton(
            onPressed: () => setState(() => _errorMessage = null),
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: isUncertain
                  ? const Color(0xFFD97706)
                  : const Color(0xFFDC2626),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessBanner() {
    final data = _successData!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF86EFAC)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 20,
            color: Color(0xFF16A34A),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stock updated successfully',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF15803D),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${data['variant']} (${data['sku']}): ${data['from']} → ${data['to']} units (${data['delta'] >= 0 ? '+' : ''}${data['delta']})',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF166534),
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () {
              setState(() {
                _successData = null;
                _quantity = 0;
                _quantityController.clear();
                _activeOperationId = null;
                _currentStep = 1;
              });
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF15803D),
              side: const BorderSide(color: Color(0xFF86EFAC)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            child: const Text('Adjust Another', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // 3. Main Form Card
  Widget _buildAdjustmentFormCard() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_currentStep == 1) _buildStep1SelectProduct(),
            if (_currentStep == 2) _buildStep2AdjustDetails(),
            if (_currentStep == 3) _buildStep3ReviewAndConfirm(),
            const SizedBox(height: 26),
            _buildFormNavigationButtons(),
          ],
        ),
      ),
    );
  }

  // Step 1: Select Product & Variant
  Widget _buildStep1SelectProduct() {
    final filtered = _filteredProducts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedLocation != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF8F5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE9E0D3)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    const Icon(
                      Icons.storefront_outlined,
                      size: 16,
                      color: Color(0xFF865D36),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Adjustment Location: ',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                          TextSpan(
                            text: _selectedLocation!.name,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Text(
                  'Balances reflect this location only',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF865D36),
                  ),
                ),
              ],
            ),
          ),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'Select Product & Variant',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
            Text(
              '${_products.length} products available',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF6B7280),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Search Field
        TextField(
          controller: _searchController,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Search by product name, SKU or barcode...',
            hintStyle: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
            prefixIcon: const Icon(
              Icons.search_rounded,
              size: 18,
              color: Color(0xFF6B7280),
            ),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            filled: true,
            fillColor: const Color(0xFFFAF8F5),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),

        // Product Cards List
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 260,
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No products match your search.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (ctx, i) {
                      final prod = filtered[i];
                      final isSelected = _selectedProduct?.id == prod.id;
                      return _buildProductCard(prod, isSelected);
                    },
                  ),
          ),
        ),
        const SizedBox(height: 20),

        // Variant Selector Section
        if (_selectedProduct != null) ...[
          Text(
            'Select Variant',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 8),
          if (_variants.isEmpty)
            Material(
              color: const Color(0xFFFAF8F5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'No variants found for this product.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ),
            )
          else if (_variants.length == 1)
            _buildSingleVariantCard(_variants.first)
          else
            _buildMultiVariantSelector(),
        ],
      ],
    );
  }

  Widget _buildProductCard(Product prod, bool isSelected) {
    final summary = _summaries[prod.id];
    final primarySku =
        summary?.variants.firstOrNull?.sku ??
        (prod.id.length >= 8 ? prod.id.substring(0, 8) : prod.id);
    final variantCount = summary?.variantCount ?? 1;
    final totalStock = summary?.availableQty ?? 0;
    final mediaItems = ProductMediaRepository.instance.getMediaForProduct(
      prod.id,
    );
    final primaryImg = mediaItems.isNotEmpty
        ? (mediaItems.first.remoteUrl ?? mediaItems.first.path)
        : null;

    return Material(
      color: isSelected ? const Color(0xFFFDF8F3) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? const Color(0xFF865D36) : const Color(0xFFE5E7EB),
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _onProductSelected(prod),
        hoverColor: const Color(0xFFFAF3EC),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              // Thumbnail / Icon
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 42,
                  height: 42,
                  color: const Color(0xFFFBF4EB),
                  child: primaryImg != null
                      ? SafeImage(
                          source: primaryImg,
                          fallbackIcon: Icons.checkroom_outlined,
                          iconColor: const Color(0xFF865D36),
                          fit: BoxFit.cover,
                        )
                      : const Icon(
                          Icons.checkroom_outlined,
                          size: 20,
                          color: Color(0xFF865D36),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      prod.name,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'SKU: $primarySku',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            variantCount > 1
                                ? '$variantCount variants'
                                : 'Single SKU',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF4B5563),
                            ),
                          ),
                        ),
                        Text(
                          'Stock: $totalStock units',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: totalStock > 0
                                ? const Color(0xFF15803D)
                                : const Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF865D36),
                  size: 20,
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9CA3AF),
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSingleVariantCard(ProductVariant v) {
    final title = _formatVariantTitle(v);
    final stock = _variantStockMap[v.id] ?? _currentStock;
    final otherLocs = _crossLocationStockText;

    Widget stockTextWidget;
    if (_isBalanceLoading) {
      stockTextWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: Color(0xFF865D36),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            'Loading stock...',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B7280),
            ),
          ),
        ],
      );
    } else if (_balanceFetchError != null) {
      stockTextWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Unable to load stock',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFDC2626),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: _refreshBalance,
            child: Text(
              'Retry',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF865D36),
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      );
    } else {
      stockTextWidget = Text(
        'Available: $stock units',
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: stock > 0 ? const Color(0xFF15803D) : const Color(0xFF6B7280),
        ),
      );
    }

    return Material(
      color: const Color(0xFFFDF8F3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFF865D36), width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const Icon(
              Icons.style_outlined,
              size: 20,
              color: Color(0xFF865D36),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'SKU: ${v.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      stockTextWidget,
                    ],
                  ),
                  if (otherLocs != null && otherLocs.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Other locations: $otherLocs',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF865D36),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: Color(0xFF865D36),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMultiVariantSelector() {
    final otherLocs = _crossLocationStockText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFD1D5DB)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedVariant?.id,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(8),
                itemHeight: null,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF6B7280),
                ),
                selectedItemBuilder: (context) {
                  return _variants.map((v) {
                    final title = _formatVariantTitle(v);
                    final stock = _variantStockMap[v.id] ?? 0;
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$title  •  SKU: ${v.sku}  •  Available: $stock',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList();
                },
                items: _variants.map((v) {
                  final title = _formatVariantTitle(v);
                  final stock = _variantStockMap[v.id] ?? 0;
                  final isItemSel = _selectedVariant?.id == v.id;
                  return DropdownMenuItem<String>(
                    value: v.id,
                    child: Material(
                      color: isItemSel
                          ? const Color(0xFFFAF5EE)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        tileColor: Colors.transparent,
                        selectedTileColor: const Color(0xFFFAF5EE),
                        hoverColor: const Color(0xFFFAF3EC),
                        selected: isItemSel,
                        title: Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              'SKU: ${v.sku}',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Available: $stock',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: stock > 0
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFF9CA3AF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    final found = _variants.firstWhere((v) => v.id == val);
                    setState(() {
                      _selectedVariant = found;
                      _activeOperationId = null;
                    });
                    _refreshBalance();
                  }
                },
              ),
            ),
          ),
        ),
        if (_balanceFetchError != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Unable to load stock',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDC2626),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _refreshBalance,
                child: Text(
                  'Retry',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF865D36),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (otherLocs != null && otherLocs.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Other locations: $otherLocs',
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF865D36),
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }

  // Step 2: Adjust Details
  Widget _buildStep2AdjustDetails() {
    final otherLocs = _crossLocationStockText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Current Stock Pill & Location
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE9E0D3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Current Available Stock',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                        const SizedBox(width: 4),
                        ThreadStockTooltip.fromKey(
                          TooltipKey.availableStock,
                          child: const Icon(
                            Icons.info_outline_rounded,
                            size: 13,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    if (_isBalanceLoading)
                      Text(
                        'Loading...',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      )
                    else if (_balanceFetchError != null)
                      Row(
                        children: [
                          Text(
                            'Unable to load stock',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFDC2626),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _refreshBalance,
                            child: Text(
                              'Retry',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF865D36),
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        '$_currentStock units',
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    if (otherLocs != null && otherLocs.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Other locations: $otherLocs',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF865D36),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_selectedVariant != null) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatVariantTitle(_selectedVariant),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      Text(
                        'SKU: ${_selectedVariant!.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Stock Location Selection
        Text(
          'Stock Location *',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const ValueKey('location_dropdown'),
          value: _selectedLocation?.id,
          style: ThreadStockTheme.formText(),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          hint: Text(
            'Select stock location',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
          items: _locations
              .where(
                (loc) =>
                    loc.id != 'all' &&
                    loc.id != 'none' &&
                    loc.name != 'All Locations',
              )
              .map(
                (loc) => DropdownMenuItem(
                  value: loc.id,
                  child: Text(
                    loc.name,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) {
              final found = _locations.where((l) => l.id == val).firstOrNull;
              if (found != null) {
                _onLocationChanged(found);
              }
            }
          },
        ),
        const SizedBox(height: 20),

        // Adjustment Type Selection
        Text(
          'Adjustment Type *',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 500;
            if (isNarrow) {
              return Column(
                children: [
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.add,
                    prefix: '+ ',
                    title: 'Add Stock',
                    subtitle: 'Restock / Returns',
                    icon: Icons.add_circle_outline_rounded,
                    activeBorder: const Color(0xFF16A34A),
                    activeBg: const Color(0xFFF0FDF4),
                    activeText: const Color(0xFF15803D),
                  ),
                  const SizedBox(height: 8),
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.remove,
                    prefix: '- ',
                    title: 'Remove Stock',
                    subtitle: 'Shrinkage / Damage',
                    icon: Icons.remove_circle_outline_rounded,
                    activeBorder: const Color(0xFFDC2626),
                    activeBg: const Color(0xFFFEF2F2),
                    activeText: const Color(0xFFB91C1C),
                  ),
                  const SizedBox(height: 8),
                  _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.correct,
                    prefix: '',
                    title: 'Correct Quantity',
                    subtitle: 'Physical Audit Count',
                    icon: Icons.tune_rounded,
                    activeBorder: const Color(0xFF2563EB),
                    activeBg: const Color(0xFFEFF6FF),
                    activeText: const Color(0xFF1D4ED8),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.add,
                    prefix: '+ ',
                    title: 'Add Stock',
                    subtitle: 'Restock / Returns',
                    icon: Icons.add_circle_outline_rounded,
                    activeBorder: const Color(0xFF16A34A),
                    activeBg: const Color(0xFFF0FDF4),
                    activeText: const Color(0xFF15803D),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.remove,
                    prefix: '- ',
                    title: 'Remove Stock',
                    subtitle: 'Shrinkage / Damage',
                    icon: Icons.remove_circle_outline_rounded,
                    activeBorder: const Color(0xFFDC2626),
                    activeBg: const Color(0xFFFEF2F2),
                    activeText: const Color(0xFFB91C1C),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildAdjustmentTypeCard(
                    type: StockAdjustmentType.correct,
                    prefix: '',
                    title: 'Correct Quantity',
                    subtitle: 'Physical Audit Count',
                    icon: Icons.tune_rounded,
                    activeBorder: const Color(0xFF2563EB),
                    activeBg: const Color(0xFFEFF6FF),
                    activeText: const Color(0xFF1D4ED8),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Quantity Entry
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _adjustmentType == StockAdjustmentType.correct
                        ? 'Actual Counted / New Quantity'
                        : 'Quantity *',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (_adjustmentType != StockAdjustmentType.correct) ...[
                        IconButton(
                          onPressed: _quantity > 1
                              ? () {
                                  setState(() {
                                    _quantity--;
                                    _quantityController.text = '$_quantity';
                                  });
                                }
                              : null,
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 22,
                          ),
                          color: const Color(0xFF865D36),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: KeyedSubtree(
                          key: const ValueKey('adjustment_qty_input'),
                          child: TextFormField(
                            key: ValueKey('input_${_adjustmentType.name}'),
                            controller: _quantityController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign:
                                _adjustmentType == StockAdjustmentType.correct
                                ? TextAlign.left
                                : TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF181513),
                            ),
                            decoration: InputDecoration(
                              hintText: '0',
                              hintStyle: GoogleFonts.inter(
                                color: const Color(0xFF9CA3AF),
                                fontSize: 14,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: _isRemoveExceedingStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD1D5DB),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: _isRemoveExceedingStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF865D36),
                                  width: 1.5,
                                ),
                              ),
                              isDense: true,
                            ),
                            onChanged: (val) {
                              final parsed = int.tryParse(val.trim()) ?? 0;
                              setState(() {
                                if (_adjustmentType ==
                                    StockAdjustmentType.correct) {
                                  _targetQuantity = parsed;
                                } else {
                                  _quantity = parsed;
                                }
                              });
                            },
                          ),
                        ),
                      ),
                      if (_adjustmentType != StockAdjustmentType.correct) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              _quantity++;
                              _quantityController.text = '$_quantity';
                            });
                          },
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 22,
                          ),
                          color: const Color(0xFF865D36),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ],
                  ),
                  if (_isRemoveExceedingStock) ...[
                    const SizedBox(height: 4),
                    Text(
                      'You cannot remove more than the available stock.',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stock Calculation Preview',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF8F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ThreadStockTooltip(
                          title: 'New Available Stock',
                          description:
                              'Calculated sellable balance that will take effect upon confirmation.',
                          icon: Icons.inventory_2_outlined,
                          accent: TooltipAccent.inventory,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'New Available:',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 12,
                                color: Color(0xFF9CA3AF),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          (_quantity > 0 ||
                                  _adjustmentType ==
                                      StockAdjustmentType.correct)
                              ? '$_expectedStock units'
                              : '$_currentStock units',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _isRemoveExceedingStock
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF181513),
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
        const SizedBox(height: 20),

        // Reason Dropdown (Context-aware)
        ThreadStockTooltip(
          title: 'Adjustment Reason',
          description:
              'Classifies the inventory movement for audit trails and accounting logs.',
          icon: Icons.category_outlined,
          accent: TooltipAccent.inventory,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Reason *',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.info_outline_rounded,
                size: 12,
                color: Color(0xFF9CA3AF),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const ValueKey('reason_dropdown'),
          value: _selectedReason,
          style: ThreadStockTheme.formText(),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          hint: Text(
            'Select reason',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
          items: _currentReasons
              .map(
                (r) => DropdownMenuItem(
                  value: r,
                  child: Text(
                    r,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _selectedReason = val);
          },
        ),
        const SizedBox(height: 16),

        // Reference (Optional)
        Text(
          'Reference Number / PO / Audit ID (Optional)',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _refController,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'e.g. AUD-2026-09 or PO-8831',
            hintStyle: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF9CA3AF),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
        ),
        const SizedBox(height: 16),

        // Notes (Optional)
        Text(
          'Notes (Optional)',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _notesController,
          maxLines: 2,
          style: GoogleFonts.inter(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Add context or explanation for this adjustment...',
            hintStyle: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF9CA3AF),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: Color(0xFF865D36),
                width: 1.5,
              ),
            ),
            isDense: true,
          ),
        ),
      ],
    );
  }

  Widget _buildAdjustmentTypeCard({
    required StockAdjustmentType type,
    required String title,
    String prefix = '',
    required String subtitle,
    required IconData icon,
    required Color activeBorder,
    required Color activeBg,
    required Color activeText,
  }) {
    final isSelected = _adjustmentType == type;

    return Material(
      color: isSelected ? activeBg : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? activeBorder : const Color(0xFFD1D5DB),
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          setState(() {
            _adjustmentType = type;
            _activeOperationId = null;
            if (_selectedReason != null &&
                !_currentReasons.contains(_selectedReason)) {
              _selectedReason = null;
            }
            if (type == StockAdjustmentType.correct) {
              _targetQuantity = _currentStock;
              _quantityController.text = '$_targetQuantity';
            } else {
              _quantityController.text = _quantity > 0 ? '$_quantity' : '';
            }
          });
        },
        hoverColor: const Color(0xFFFAF3EC),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? activeText : const Color(0xFF6B7280),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (prefix.isNotEmpty)
                          Text(
                            prefix,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? activeText
                                  : const Color(0xFF181513),
                            ),
                          ),
                        Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? activeText
                                : const Color(0xFF181513),
                          ),
                          maxLines: 1,
                        ),
                      ],
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        color: const Color(0xFF6B7280),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Step 3: Review & Confirm
  Widget _buildStep3ReviewAndConfirm() {
    final delta = _delta;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Review Adjustment',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Please verify the adjustment details below before writing to inventory.',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE9E0D3)),
          ),
          child: Column(
            children: [
              _buildReviewRow('Product', _selectedProduct?.name ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Variant', _formatVariantTitle(_selectedVariant)),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('SKU', _selectedVariant?.sku ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Location', _selectedLocation?.name ?? '—'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Current Stock', '$_currentStock units'),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow(
                'Stock Change',
                '${delta >= 0 ? '+' : ''}$delta units',
                highlightColor: delta < 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF16A34A),
              ),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow(
                'Resulting Available Stock',
                '$_expectedStock units',
                isBold: true,
                highlightColor: const Color(0xFF865D36),
              ),
              const Divider(height: 16, color: Color(0xFFE5E7EB)),
              _buildReviewRow('Reason', _selectedReason ?? '—'),
              if (_refController.text.trim().isNotEmpty) ...[
                const Divider(height: 16, color: Color(0xFFE5E7EB)),
                _buildReviewRow('Reference', _refController.text.trim()),
              ],
              if (_notesController.text.trim().isNotEmpty) ...[
                const Divider(height: 16, color: Color(0xFFE5E7EB)),
                _buildReviewRow('Notes', _notesController.text.trim()),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewRow(
    String label,
    String value, {
    Color? highlightColor,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color: highlightColor ?? const Color(0xFF181513),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFormNavigationButtons() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (_currentStep > 1)
          OutlinedButton(
            onPressed: () {
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) {
                _confirmAbandonUnresolvedOperation(
                  onConfirmed: () => setState(() => _currentStep--),
                );
              } else {
                setState(() => _currentStep--);
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF374151),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: const Text('Back'),
          )
        else
          const SizedBox.shrink(),

        if (_currentStep == 1)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: (_selectedProduct != null &&
                    _selectedVariant != null &&
                    _balanceFetchError == null &&
                    !_isBalanceLoading)
                ? () => setState(() => _currentStep = 2)
                : null,
            child: const Text('Continue'),
          )
        else if (_currentStep == 2)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: _isFormValid
                ? () => setState(() => _currentStep = 3)
                : null,
            child: const Text('Review Adjustment'),
          )
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_lifecycleState ==
                  StockAdjustmentLifecycleState.outcomeUncertain) ...[
                OutlinedButton(
                  key: const ValueKey('abandon_adjustment_btn'),
                  onPressed: () => _confirmAbandonUnresolvedOperation(
                    onConfirmed: () => setState(() => _currentStep = 1),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Abandon & Reset'),
                ),
                const SizedBox(width: 12),
              ],
              ElevatedButton(
                key: const ValueKey('confirm_adjustment_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _lifecycleState ==
                          StockAdjustmentLifecycleState.outcomeUncertain
                      ? const Color(0xFFD97706)
                      : const Color(0xFF865D36),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 10,
                  ),
                ),
                onPressed: (_isFormValid && !_isSubmitting)
                    ? _performStockAdjustment
                    : null,
                child: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        _lifecycleState ==
                                StockAdjustmentLifecycleState.outcomeUncertain
                            ? 'Retry / Check Status'
                            : 'Confirm Adjustment',
                      ),
              ),
            ],
          ),
      ],
    );
  }

  // 4. Right-side Summary Card
  Widget _buildSummaryCard() {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    final hasValidInputs = _isFormValid;
    final delta = _delta;

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Adjustment Summary',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                if (hasValidInputs)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF4EB),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Ready',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF865D36),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Contextual display: before complete input vs after valid input
            if (!hasValidInputs) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE9E0D3)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.tune_rounded,
                      size: 18,
                      color: Color(0xFF865D36),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Select a variant and enter adjustment details.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              _buildSummaryRow('Product', _selectedProduct?.name ?? '—'),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'Variant',
                _formatVariantTitle(_selectedVariant),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow('SKU', _selectedVariant?.sku ?? '—'),
              const SizedBox(height: 8),
              _buildSummaryRow('Location', _selectedLocation?.name ?? '—'),
              const Divider(height: 18, color: Color(0xFFE5E7EB)),
              _buildSummaryRow('Current', '$_currentStock units'),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'Stock Change',
                '${delta >= 0 ? '+' : ''}$delta units',
                color: delta < 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF16A34A),
                bold: true,
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                'New Available Stock',
                '$_expectedStock units',
                color: const Color(0xFF865D36),
                bold: true,
              ),
              if (_selectedReason != null) ...[
                const SizedBox(height: 8),
                _buildSummaryRow('Reason', _selectedReason!),
              ],
            ],

            const SizedBox(height: 20),

            // CTA Button
            SizedBox(
              width: double.infinity,
              child: (!canAdjust)
                  ? ThreadStockTooltip.disabled(
                      title: 'Adjust Stock',
                      reason:
                          'You need inventory.adjust permission to modify stock levels.',
                      child: ElevatedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.lock_outline_rounded, size: 18),
                        label: Text(
                          _currentStep < 3
                              ? 'Review Adjustment'
                              : 'Confirm & Adjust Stock',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      ),
                    )
                  : (!hasValidInputs && _currentStep == 3)
                  ? ThreadStockTooltip.disabled(
                      title: 'Confirm Adjustment',
                      reason:
                          'Complete all required adjustment fields before confirming.',
                      child: ElevatedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          'Confirm & Adjust Stock',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed:
                          (!canAdjust || !hasValidInputs || _isSubmitting)
                          ? null
                          : () {
                              if (_currentStep == 1) {
                                setState(() => _currentStep = 2);
                              } else if (_currentStep == 2) {
                                setState(() => _currentStep = 3);
                              } else {
                                _performStockAdjustment();
                              }
                            },
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        _isSubmitting
                            ? 'Adjusting Stock...'
                            : _currentStep < 3
                            ? 'Review Adjustment'
                            : 'Confirm & Adjust Stock',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        elevation: 0,
                      ),
                    ),
            ),
            if (!canAdjust) ...[
              const SizedBox(height: 8),
              Text(
                'Requires inventory.adjust permission',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: const Color(0xFF9CA3AF),
                ),
                textAlign: TextAlign.center,
              ),
            ] else if (!hasValidInputs) ...[
              const SizedBox(height: 8),
              Text(
                'Complete all required fields to continue',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: const Color(0xFF9CA3AF),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(
    String label,
    String value, {
    Color? color,
    bool bold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6B7280),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: color ?? const Color(0xFF181513),
            ),
          ),
        ),
      ],
    );
  }

  // 5. Simplified Audit Trail Note
  Widget _buildAuditNote() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF4EB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9E0D3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded, color: Color(0xFF865D36), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Every stock adjustment is recorded in Stock History.',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF634832),
              ),
            ),
          ),
          if (widget.onViewHistory != null)
            TextButton(
              onPressed: widget.onViewHistory,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF865D36),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'View Stock History',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
