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

part 'stock_adjustment_parts/stock_adjustment_persistence.dart';
part 'stock_adjustment_parts/stock_adjustment_step1_product.dart';
part 'stock_adjustment_parts/stock_adjustment_step2_details.dart';
part 'stock_adjustment_parts/stock_adjustment_step3_summary.dart';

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
  void _updateState(VoidCallback fn) => setState(fn);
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


  bool get _isRemoveExceedingStock =>
      _adjustmentType == StockAdjustmentType.remove &&
      _quantity > _currentStock;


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

}
