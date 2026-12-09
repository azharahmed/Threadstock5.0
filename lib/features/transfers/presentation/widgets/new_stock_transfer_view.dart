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

class TransferManifestItem {
  TransferManifestItem({
    required this.name,
    required this.categoryVariant,
    required this.sku,
    required this.imagePath,
    required this.srcAvailable,
    required this.transferQty,
    this.unit = 'units',
    this.isSelected = false,
    this.variantId,
    this.productId,
    this.unitCost = 0.0,
  });

  final String name;
  final String categoryVariant;
  final String sku;
  final String imagePath;
  int srcAvailable;
  int transferQty;
  final String unit;
  bool isSelected;
  final String? variantId;
  final String? productId;
  double unitCost;

  bool get needsAttention => transferQty > srcAvailable || srcAvailable <= 0;
}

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

  void _handleBusinessContextChanged() {
    _contextGeneration++;
    _onPickerContextInvalidated?.call();
    if (!mounted) return;
    setState(() {
      _items.clear();
      _fromLocation = '';
      _toLocation = '';
      _isLoadingLocations = true;
      _checkUnresolvedOperation();
    });
    _loadLocations();
  }

  List<StockLocation> get _activeLocations => _locations
      .where((l) => l.status.toLowerCase().trim() == 'active')
      .toList();

  List<String> get _toLocationOptions {
    final active = _activeLocations;
    return active
        .map((l) => l.name)
        .where((name) => name != _fromLocation)
        .toList();
  }

  double get _totalEstimatedCargoValue {
    return _items.fold(0.0, (sum, it) => sum + (it.transferQty * it.unitCost));
  }

  String _formatCurrency(double amount) {
    if (amount == amount.truncateToDouble()) {
      final intPart = amount.toInt();
      return '₹${intPart.toString().replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(2)}';
  }

  Future<void> _loadLocations({String? newlyCreatedName}) async {
    final gen = ++_locationLoadGen;
    final startBiz = CurrentBusinessService.instance.currentBusinessId;
    try {
      final locs = await _locationRepository.getLocations();
      if (!mounted || gen != _locationLoadGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      setState(() {
        _locations = locs;
        final active = _activeLocations;
        final activeNames = active.map((l) => l.name).toSet();

        // 1. Preserve existing valid source location if present in active locations
        if (_fromLocation.isEmpty || !activeNames.contains(_fromLocation)) {
          final newFrom = active.isNotEmpty ? active.first.name : '';
          if (newFrom != _fromLocation) {
            _fromLocation = newFrom;
            _contextGeneration++;
            _onPickerContextInvalidated?.call();
          }
        }

        // 2. Determine valid destination options (active and != _fromLocation)
        final validDestinations = active
            .where((l) => l.name != _fromLocation)
            .map((l) => l.name)
            .toList();

        // 3. To Location: if newlyCreatedName is valid, select it!
        if (newlyCreatedName != null && validDestinations.contains(newlyCreatedName)) {
          _toLocation = newlyCreatedName;
        } else if (_toLocation.isNotEmpty && validDestinations.contains(_toLocation)) {
          // Keep existing valid destination
        } else if (validDestinations.isNotEmpty) {
          _toLocation = validDestinations.first;
        } else {
          _toLocation = '';
        }

        _isLoadingLocations = false;
      });
    } catch (e) {
      if (!mounted || gen != _locationLoadGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      setState(() => _isLoadingLocations = false);
    }
  }

  Future<void> _showAddLocationDialog() async {
    final createdName = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SizedBox(
          width: 720,
          height: 640,
          child: AddLocationView(
            onCancel: () => Navigator.of(ctx).pop(null),
            onCreated: (newLocationName) => Navigator.of(ctx).pop(newLocationName),
          ),
        ),
      ),
    );
    if (createdName != null && mounted) {
      await _loadLocations(newlyCreatedName: createdName);
    }
  }

  void _onFromLocationSelected(String newFrom) {
    if (newFrom == _fromLocation) return;
    _contextGeneration++;
    _onPickerContextInvalidated?.call();
    setState(() {
      _fromLocation = newFrom;
      final validTo = _toLocationOptions;
      if (!validTo.contains(_toLocation)) {
        _toLocation = validTo.isNotEmpty ? validTo.first : '';
      }
    });
    _onFromLocationChanged(newFrom);
  }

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

  int get _totalTransferUnits {
    return _items.fold(0, (sum, it) => sum + it.transferQty);
  }

  int get _totalStylesCount => _items.length;

  int get _attentionItemsCount =>
      _items.where((it) => it.needsAttention).length;

  Future<void> _onFromLocationChanged(String newLocName) async {
    if (_items.isEmpty) return;
    final loc = _locations.where((l) => l.name == newLocName).firstOrNull;
    if (loc == null) return;
    final startBiz = CurrentBusinessService.instance.currentBusinessId;
    final gen = ++_revalidateStockGen;
    final bizId = loc.businessId.isNotEmpty
        ? loc.businessId
        : (await _transfersRepo.resolveCurrentBusinessId() ??
            CurrentBusinessService.instance.currentBusinessId);
    if (!mounted || gen != _revalidateStockGen) return;
    if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
    if (bizId == null) return;
    if (!TransfersRepository.canonicalUuidRegex.hasMatch(loc.id) ||
        !TransfersRepository.canonicalUuidRegex.hasMatch(bizId)) {
      return;
    }

    try {
      final variants = await _transfersRepo
          .getTransferPickableVariants(
            businessId: bizId,
            sourceLocationId: loc.id,
          );
      if (!mounted || gen != _revalidateStockGen) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBiz) return;
      final variantStockMap = {
        for (final v in variants) v.variantId: v.availableAtSource,
      };

      setState(() {
        for (final item in _items) {
          if (item.variantId != null) {
            item.srcAvailable = variantStockMap[item.variantId] ?? 0;
          }
        }
      });

      final attentionCount = _attentionItemsCount;
      if (attentionCount > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$attentionCount transfer item${attentionCount > 1 ? "s need" : " needs"} attention after changing the source location.',
            ),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      debugPrint('[NewStockTransferView] revalidation error: $e');
    }
  }

  Future<void> _handleNavigateBack() async {
    if (_isSaving) return;
    final hasDirtyState =
        _items.isNotEmpty || _notesController.text.trim().isNotEmpty;
    if (hasDirtyState) {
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
      if (shouldDiscard != true) return;
    }
    if (!mounted) return;
    if (widget.onNavigateBack != null) {
      widget.onNavigateBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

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

  void _checkUnresolvedOperation() {
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final uid = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId ?? '';
    if (bizId.isNotEmpty && uid.isNotEmpty) {
      _unresolvedOp = PendingTransferOperationStore.instance.getUnresolvedCreate(
        businessId: bizId,
        userId: uid,
      );
    } else {
      _unresolvedOp = null;
    }
  }

  Future<void> _reconcileUnresolvedOperation() async {
    final op = _unresolvedOp;
    if (op == null) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final uid = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId ?? '';
    if (bizId.isEmpty || uid.isEmpty) return;

    setState(() {
      _isReconciling = true;
      _reconciliationMessage = null;
    });

    try {
      // Conservative Reconciliation:
      // The backend RPC create_stock_transfer does not accept or store an idempotency request UUID.
      // Therefore, client-side heuristic matching on source/destination/notes CANNOT confirm invocation.
      // Retain unresolved intent until deterministic evidence exists.
      await _transfersRepo.getTransfers(businessId: bizId);
      if (!mounted) return;

      setState(() {
        _isReconciling = false;
        _reconciliationMessage =
            'Transfer create outcome remains uncertain. Because create_stock_transfer does not support an idempotency request UUID, existing transfers cannot prove this invocation committed without deterministic evidence. Form input is preserved; resubmission remains blocked to protect inventory invariants.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isReconciling = false;
        _reconciliationMessage =
            'Reconciliation query failed: ${e.toString().replaceAll('Exception: ', '')}. Retaining uncertainty.';
      });
    }
  }

  Widget _buildUnresolvedBanner() {
    final op = _unresolvedOp;
    if (op == null) return const SizedBox.shrink();

    final opType = op.operationType == 'create_and_ship' ? 'creation and shipment' : 'creation';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFD97706),
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Transfer creation outcome uncertain',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A previous attempt to execute transfer $opType (Op: ${op.operationId.substring(0, 8)}...) encountered an indeterminate network interruption or timeout. Form input is preserved. Because transfer creation lacks server-side request deduplication, blind resubmission is blocked to protect inventory invariants.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF78350F),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _isReconciling ? null : _reconcileUnresolvedOperation,
                icon: _isReconciling
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF92400E),
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 16, color: Color(0xFF92400E)),
                label: Text(
                  _isReconciling ? 'Checking...' : 'Verify Status',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF92400E),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFFDE68A)),
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
          if (_reconciliationMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                _reconciliationMessage!,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _isSaving = false;

  Future<void> _handleSaveTransfer({required bool isShip}) async {
    if (_isSaving || _unresolvedOp != null) return;
    if (!AuthorizationService.instance.can('transfers.manage')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unauthorized: transfer management permission required.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_activeLocations.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'At least 2 active locations required to transfer stock.',
          ),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final fromLoc = _locations
        .where((l) => l.name == _fromLocation)
        .firstOrNull;
    final toLoc = _locations.where((l) => l.name == _toLocation).firstOrNull;

    if (fromLoc == null || toLoc == null || fromLoc.id == toLoc.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Source and destination locations must be different.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one item to the transfer manifest.'),
          backgroundColor: Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_attentionItemsCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$_attentionItemsCount transfer item${_attentionItemsCount > 1 ? "s" : ""} exceed available stock at source. Please adjust quantities.',
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Synchronously acquire busy guard BEFORE first await to eliminate race conditions
    setState(() => _isSaving = true);
    final startBizId = CurrentBusinessService.instance.currentBusinessId;

    String? inFlightOpId;

    try {
      final bizId = await _transfersRepo.resolveCurrentBusinessId();
      final userId = AuthService.instance.currentUser?.id ?? (await _transfersRepo.resolveCurrentUserId());
      if (!mounted) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBizId) {
        return;
      }
      if (bizId == null || bizId.isEmpty || userId == null || userId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Missing active business or actor context. Transfer creation cancelled.'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (!AuthorizationService.instance.can('transfers.manage')) {
        throw StateError('Unauthorized: transfer management permission required.');
      }

      _checkUnresolvedOperation();
      if (_unresolvedOp != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Cannot create transfer: An unresolved create operation already exists for this business. Resubmission blocked until reconciliation.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final lines = _items.map((it) {
        return {
          'product_name': it.name,
          'sku': it.sku,
          'quantity': it.transferQty,
          if (it.variantId != null) 'variant_id': it.variantId,
        };
      }).toList();

      final opId = PendingTransferOperationStore.generateOperationId();
      inFlightOpId = opId;
      try {
        await PendingTransferOperationStore.instance.recordInFlight(
          operationId: opId,
          businessId: bizId,
          userId: userId,
          transferId: 'pending_create_$opId',
          operationType: isShip ? 'create_and_ship' : 'create',
          sourceLocationId: fromLoc.id,
          destinationLocationId: toLoc.id,
          payload: {
            'is_ship': isShip,
            'notes': _notesController.text.trim(),
            'lines': lines,
          },
          baseline: {
            'items_count': _items.length,
          },
        );
      } catch (e) {
        // FAIL CLOSED: Zero dispatch calls if persistence fails
        _checkUnresolvedOperation();
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Cannot create transfer: Failed to persist durable operation safely ($e).'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      // Recheck context and permissions after journal await before RPC dispatch
      final postJournalBizId = CurrentBusinessService.instance.currentBusinessId;
      final postJournalUserId = AuthService.instance.currentUser?.id ?? _transfersRepo.currentUserId;
      if (postJournalBizId != startBizId ||
          postJournalUserId != userId ||
          !AuthorizationService.instance.can('transfers.manage')) {
        return;
      }

      final res = await _transfersRepo.createTransfer(
        businessId: bizId,
        sourceLocationId: fromLoc.id,
        destinationLocationId: toLoc.id,
        status: isShip ? 'in_transit' : 'draft',
        notes: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : null,
        lines: lines,
      );

      await PendingTransferOperationStore.instance.markConfirmed(opId);
      _unresolvedOp = null;

      if (!mounted) return;
      if (CurrentBusinessService.instance.currentBusinessId != startBizId) {
        return;
      }

      if (res['id'] != null || res['status'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isShip
                  ? 'Stock transfer shipped successfully.'
                  : 'Transfer draft saved successfully.',
            ),
            backgroundColor: const Color(0xFF181513),
            behavior: SnackBarBehavior.floating,
          ),
        );
        if (isShip) {
          widget.onShipTransfer?.call();
        } else {
          widget.onSaveDraft?.call();
        }
      }
    } catch (e) {
      if (inFlightOpId != null) {
        final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
        if (isRejection) {
          await PendingTransferOperationStore.instance.markDefinitelyRejected(
            inFlightOpId,
            errorDetails: e.toString(),
          );
          _unresolvedOp = null;
          if (mounted) {
            final errText = e.toString().replaceAll('Exception: ', '');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Transfer creation rejected: $errText'),
                backgroundColor: const Color(0xFFDC2626),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        } else {
          await PendingTransferOperationStore.instance.markOutcomeUncertain(
            inFlightOpId,
            errorDetails: e.toString(),
          );
          _checkUnresolvedOperation();
          if (mounted) {
            final isConfirmationFailure = e.toString().contains('Authoritative confirmation failed') ||
                e.toString().contains('malformed') ||
                e.toString().contains('contradictory');
            final messageText = isConfirmationFailure
                ? 'Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain. Form input is preserved; blind resubmission is blocked to prevent duplicate orders.'
                : 'Transfer creation outcome could not be confirmed. Outcome is uncertain. Form input is preserved; blind resubmission is blocked to prevent duplicate orders.';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(messageText),
                backgroundColor: const Color(0xFFD97706),
                duration: const Duration(seconds: 6),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      } else {
        if (mounted) {
          final errText = e.toString().replaceAll('Exception: ', '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: $errText'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // 1. Header Row
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: _handleNavigateBack,
              ),
              const SizedBox(width: 8),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF4EB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.swap_horiz_rounded,
                  size: 26,
                  color: Color(0xFFB45309),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'New Stock Transfer',
                      style: GoogleFonts.inter(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF111827),
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Move physical inventory between warehouses or retail locations.',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Row(
          children: [
            OutlinedButton(
              onPressed: (_activeLocations.length < 2 || _isSaving || _unresolvedOp != null)
                  ? null
                  : () => _handleSaveTransfer(isShip: false),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1F2937),
                disabledForegroundColor: const Color(0xFF9CA3AF),
                side: const BorderSide(color: Color(0xFFD1D5DB)),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF1F2937),
                      ),
                    )
                  : const Text('Save Draft'),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: (_activeLocations.length < 2)
                  ? 'At least 2 active locations required to transfer stock'
                  : (_items.isEmpty
                        ? 'Add items to manifest to transfer'
                        : 'Ship this transfer and update stock levels'),
              child: ElevatedButton(
                onPressed:
                    (_activeLocations.length < 2 || _items.isEmpty || _isSaving || _unresolvedOp != null)
                    ? null
                    : () => _handleSaveTransfer(isShip: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  disabledBackgroundColor: const Color(0xFFE2E8F0),
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Ship Transfer'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Left Card 1: Origin & Destination Details
  Widget _buildOriginDestinationCard() {
    final active = _activeLocations;
    final hasEnoughLocations = active.length >= 2;
    final fromLocationNames = active.isNotEmpty
        ? active.map((l) => l.name).toList()
        : (_locations.isNotEmpty
              ? _locations.map((l) => l.name).toList()
              : ['No locations available']);
    final safeFrom = fromLocationNames.contains(_fromLocation)
        ? _fromLocation
        : fromLocationNames.first;
    final toLocationNames = _toLocationOptions;
    final safeTo = toLocationNames.contains(_toLocation)
        ? _toLocation
        : (toLocationNames.isNotEmpty ? toLocationNames.first : '');

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.location_on_outlined,
            title: 'Origin & Destination Details',
            subtitle:
                'Select source and destination locations with expected delivery details.',
            trailing: TextButton.icon(
              key: const Key('add_location_action_btn'),
              onPressed: _showAddLocationDialog,
              icon: const Icon(
                Icons.add_rounded,
                size: 16,
                color: Color(0xFFBA8A55),
              ),
              label: Text(
                'Add Location',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFBA8A55),
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (!_isLoadingLocations && active.length < 2) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: Color(0xFFB45309),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Transfers require at least two active locations.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    active.length == 1
                        ? 'You currently have 1 active location: ${active.first.name}.\nAdd another active location before creating an inter-location transfer.'
                        : 'You currently have 0 active locations.\nAdd active locations before creating an inter-location transfer.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF92400E),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    key: const Key('add_another_location_btn'),
                    onPressed: _showAddLocationDialog,
                    icon: const Icon(Icons.add_location_alt_rounded, size: 16),
                    label: const Text('Add Another Location'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFB45309),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          if (_attentionItemsCount > 0) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFDC2626),
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$_attentionItemsCount transfer item${_attentionItemsCount > 1 ? "s need" : " needs"} attention after changing the source location.',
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
            const SizedBox(height: 16),
          ],

          // From and To Locations
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('From Location', isRequired: true),
                    const SizedBox(height: 6),
                    _buildDropdown(
                      key: const Key('from_location_dropdown'),
                      value: safeFrom,
                      items: fromLocationNames,
                      onChanged: (val) {
                        if (val != null) {
                          _onFromLocationSelected(val);
                        }
                      },
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Source stock location',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildFieldLabel('To Location', isRequired: true),
                        InkWell(
                          key: const Key('to_location_add_btn'),
                          onTap: _showAddLocationDialog,
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.add_rounded,
                                  size: 13,
                                  color: Color(0xFFBA8A55),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'Add Location',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFBA8A55),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    !hasEnoughLocations
                        ? InkWell(
                            key: const Key('add_destination_placeholder_btn'),
                            onTap: _showAddLocationDialog,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              height: 42,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF9FAFB),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE5E7EB),
                                ),
                              ),
                              alignment: Alignment.centerLeft,
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 16,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Add destination location...',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _buildDropdown(
                            key: const Key('to_location_dropdown'),
                            value: safeTo,
                            items: toLocationNames,
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _toLocation = val);
                              }
                            },
                          ),
                    const SizedBox(height: 4),
                    Text(
                      'Destination stock location',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Dispatch Notes
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFieldLabel('Dispatch Notes'),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD1D5DB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TextField(
                      controller: _notesController,
                      maxLines: 2,
                      maxLength: 200,
                      buildCounter:
                          (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF1F2937),
                      ),
                      decoration: const InputDecoration(
                        contentPadding: EdgeInsets.all(10),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 6),
                      child: Text(
                        '/200',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF9CA3AF),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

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

        debugPrint('[NewStockTransferView] load transfer variants error: $e');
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

    fetchVariants();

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

  Widget _buildPickerSearchList({
    required TextEditingController searchController,
    required FocusNode searchFocusNode,
    required ValueChanged<String> onSearchChanged,
    required VoidCallback onScanTap,
    required String selectedFilter,
    required ValueChanged<String> onFilterChanged,
    required int allVariantsCount,
    required List<TransferPickableVariant> visibleVariants,
    required int focusedIndex,
    required String rawQuery,
    required String fromLocation,
    required ValueChanged<TransferPickableVariant> onSelectVariant,
    bool isLoading = false,
    String? loadError,
    VoidCallback? onRetry,
    bool hasTransferableStock = true,
  }) {
    final filters = ['All', 'In Stock', 'Low Stock'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        // Search & Scan Row
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('transfer_item_search_field'),
                controller: searchController,
                focusNode: searchFocusNode,
                onChanged: onSearchChanged,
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
                  suffixIcon: searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 16),
                          color: const Color(0xFF94A3B8),
                          onPressed: () {
                            searchController.clear();
                            onSearchChanged('');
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
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onScanTap,
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                size: 16,
                color: Color(0xFFB45309),
              ),
              label: Text(
                'Scan',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB45309),
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFFDE68A)),
                backgroundColor: const Color(0xFFFFFBEB),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Quick Filter Chips
        Row(
          children: filters.map((f) {
            final isSelected = selectedFilter == f;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(f),
                selected: isSelected,
                onSelected: (_) => onFilterChanged(f),
                selectedColor: const Color(0xFF181513),
                labelStyle: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF475569),
                ),
                backgroundColor: const Color(0xFFF1F5F9),
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),

        // Results Section
        Expanded(
          child: Builder(
            builder: (_) {
              if (isLoading) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Loading inventory from $fromLocation...',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (loadError != null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 40,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Unable to load transferable inventory',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          loadError == 'Unable to load transferable inventory'
                              ? 'Please check your connection and try again.'
                              : loadError,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          key: const Key('transfer_picker_retry_btn'),
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retry'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF181513),
                            foregroundColor: Colors.white,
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

              if (allVariantsCount == 0 ||
                  !hasTransferableStock ||
                  (visibleVariants.isEmpty && rawQuery.isEmpty && selectedFilter == 'All')) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.warehouse_outlined,
                          size: 40,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No stock is available to transfer from $fromLocation.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              if (visibleVariants.isEmpty && rawQuery.isNotEmpty) {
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
                          'No matching inventory found',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Try a product name, SKU, barcode, color or size.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              if (visibleVariants.isEmpty && selectedFilter != 'All') {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.filter_alt_off_rounded,
                          size: 36,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No $selectedFilter inventory found',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Try selecting "All" or a different filter.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: visibleVariants.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                itemBuilder: (context, idx) {
                  final v = visibleVariants[idx];
                  final isFocused = idx == focusedIndex;
                  final isOos = v.isOutOfStock;

                  return Opacity(
                    opacity: isOos ? 0.55 : 1.0,
                    child: InkWell(
                      onTap: () => onSelectVariant(v),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isFocused
                              ? const Color(0xFFFFFBF0)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: isFocused
                              ? Border.all(color: const Color(0xFFFDE68A))
                              : null,
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                width: 38,
                                height: 38,
                                color: const Color(0xFFF1F5F9),
                                child:
                                    (v.imageUrl != null &&
                                        v.imageUrl!.isNotEmpty)
                                    ? (v.imageUrl!.startsWith('http')
                                          ? Image.network(
                                              v.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.checkroom_rounded,
                                                    size: 18,
                                                    color: Color(0xFF94A3B8),
                                                  ),
                                            )
                                          : Image.asset(
                                              v.imageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.checkroom_rounded,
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
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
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
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isOos
                                        ? const Color(0xFFFEF2F2)
                                        : const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isOos
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFFBBF7D0),
                                    ),
                                  ),
                                  child: Text(
                                    isOos
                                        ? 'Out of stock at $fromLocation'
                                        : '${v.availableAtSource} available',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isOos
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF16A34A),
                                    ),
                                  ),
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
          ),
        ),
      ],
    );
  }

  Widget _buildPickerSelectedItemView({
    required TransferPickableVariant selectedVariant,
    required TransferManifestItem? existingItem,
    required TextEditingController qtyController,
    required FocusNode qtyFocusNode,
    required String fromLocation,
    required int enteredQty,
    required bool isQtyValid,
    required VoidCallback onChangeItem,
    required VoidCallback onQtyChanged,
  }) {
    final remainingStock = selectedVariant.availableAtSource - enteredQty;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Item',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              TextButton.icon(
                onPressed: onChangeItem,
                icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                label: const Text('Change Item'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFB45309),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Selected item card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBF0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 46,
                    height: 46,
                    color: Colors.white,
                    child:
                        (selectedVariant.imageUrl != null &&
                            selectedVariant.imageUrl!.isNotEmpty)
                        ? (selectedVariant.imageUrl!.startsWith('http')
                              ? Image.network(
                                  selectedVariant.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 22,
                                    color: Color(0xFF94A3B8),
                                  ),
                                )
                              : Image.asset(
                                  selectedVariant.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.checkroom_rounded,
                                    size: 22,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ))
                        : const Icon(
                            Icons.checkroom_rounded,
                            size: 22,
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
                              selectedVariant.productName,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1E293B),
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
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Text(
                              selectedVariant.variantDisplay,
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
                        'SKU: ${selectedVariant.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Available at $fromLocation: ${selectedVariant.availableAtSource} units',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Duplicate in manifest notice (Requirement 11)
          if (existingItem != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${selectedVariant.productName} — ${selectedVariant.variantDisplay} is already in this transfer (current qty: ${existingItem.transferQty}).',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Transfer Quantity
          Text(
            'Transfer Quantity',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('transfer_item_qty_field'),
            controller: qtyController,
            focusNode: qtyFocusNode,
            keyboardType: TextInputType.number,
            onChanged: (_) => onQtyChanged(),
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF0F172A),
            ),
            decoration: InputDecoration(
              hintText: 'Enter quantity',
              errorText: enteredQty > selectedVariant.availableAtSource
                  ? 'Only ${selectedVariant.availableAtSource} units are available at $fromLocation.'
                  : (enteredQty <= 0 && qtyController.text.trim().isNotEmpty
                        ? 'Quantity must be greater than zero.'
                        : null),
              errorStyle: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFDC2626),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF181513)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Remaining stock preview (Requirement 10)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                _buildStockPreviewRow(
                  'Available now',
                  '${selectedVariant.availableAtSource} units',
                ),
                const SizedBox(height: 6),
                _buildStockPreviewRow(
                  'Transfer',
                  '${isQtyValid ? enteredQty : 0} units',
                ),
                const Divider(height: 14, color: Color(0xFFE2E8F0)),
                _buildStockPreviewRow(
                  'Remaining at source',
                  '${isQtyValid ? remainingStock : selectedVariant.availableAtSource} units',
                  isBold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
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

  // Left Card 2: Transfer Cargo Manifest
  Widget _buildManifestCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: _buildCardHeader(
                    icon: Icons.inventory_2_outlined,
                    title: 'Transfer Cargo Manifest',
                    subtitle: 'Add products and specify transfer quantities.',
                  ),
                ),
                const SizedBox(width: 12),
                Row(
                  children: [
                    Container(
                      width: 180,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFD1D5DB)),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            size: 15,
                            color: Color(0xFF9CA3AF),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _searchManifestController,
                              style: GoogleFonts.inter(fontSize: 12),
                              decoration: const InputDecoration(
                                hintText: 'Search or scan items...',
                                hintStyle: TextStyle(
                                  color: Color(0xFF9CA3AF),
                                  fontSize: 11.5,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Tooltip(
                      message: _activeLocations.length < 2
                          ? 'At least 2 active locations required to transfer stock'
                          : 'Add items to manifest',
                      child: OutlinedButton.icon(
                        key: const Key('add_items_to_manifest_btn'),
                        onPressed: _activeLocations.length < 2
                            ? null
                            : _showAddItemDialog,
                        icon: const Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: Color(0xFFB45309),
                        ),
                        label: const Text('Add Items'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB45309),
                          disabledForegroundColor: const Color(0xFF9CA3AF),
                          side: BorderSide(
                            color: _activeLocations.length < 2
                                ? const Color(0xFFE5E7EB)
                                : const Color(0xFFD97706),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: Icon(
                    Icons.check_box_outline_blank,
                    size: 16,
                    color: const Color(0xFFCBD5E1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 38,
                  child: Text(
                    'Product',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                Expanded(
                  flex: 20,
                  child: Text(
                    'SKU',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                Expanded(
                  flex: 16,
                  child: Text(
                    'Src Available',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                Expanded(
                  flex: 14,
                  child: Text(
                    'Transfer Qty',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                Expanded(
                  flex: 10,
                  child: Text(
                    'Unit',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                const SizedBox(width: 28),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Rows
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 36,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No items in transfer manifest',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add items to be transferred between locations.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final item in _items) ...[
              ThreadStockHoverRow(
                isSelected: item.isSelected,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () =>
                          setState(() => item.isSelected = !item.isSelected),
                      child: SizedBox(
                        width: 20,
                        child: Icon(
                          item.isSelected
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank,
                          size: 16,
                          color: item.isSelected
                              ? const Color(0xFFB45309)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Product thumbnail and info
                    Expanded(
                      flex: 38,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: item.imagePath.isNotEmpty
                                ? (item.imagePath.startsWith('http')
                                      ? Image.network(
                                          item.imagePath,
                                          width: 36,
                                          height: 36,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            width: 36,
                                            height: 36,
                                            color: const Color(0xFFF1F5F9),
                                            child: const Icon(
                                              Icons.checkroom_rounded,
                                              size: 18,
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                        )
                                      : Image.asset(
                                          item.imagePath,
                                          width: 36,
                                          height: 36,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            width: 36,
                                            height: 36,
                                            color: const Color(0xFFF1F5F9),
                                            child: const Icon(
                                              Icons.checkroom_rounded,
                                              size: 18,
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ))
                                : Container(
                                    width: 36,
                                    height: 36,
                                    color: const Color(0xFFF1F5F9),
                                    child: const Icon(
                                      Icons.checkroom_rounded,
                                      size: 18,
                                      color: Color(0xFF94A3B8),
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
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                                Text(
                                  item.categoryVariant,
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

                    // SKU
                    Expanded(
                      flex: 20,
                      child: Text(
                        item.sku,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF4B5563),
                        ),
                      ),
                    ),

                    // Src Available
                    Expanded(
                      flex: 16,
                      child: Text(
                        '${item.srcAvailable} units',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF4B5563),
                        ),
                      ),
                    ),

                    // Transfer Qty (Editable input box)
                    Expanded(
                      flex: 14,
                      child: Container(
                        width: 54,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: item.needsAttention
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD1D5DB),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${item.transferQty}',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: item.needsAttention
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF111827),
                          ),
                        ),
                      ),
                    ),

                    // Unit
                    Expanded(
                      flex: 10,
                      child: Text(
                        item.unit,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),

                    // Delete action
                    IconButton(
                      onPressed: () => setState(() => _items.remove(item)),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: Color(0xFF9CA3AF),
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],

          // Bottom Inventory Check Banner
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: const BoxDecoration(
                            color: Color(0xFF16A34A),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Inventory Check',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF111827),
                                ),
                              ),
                              Text(
                                'All selected items are available for transfer.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF6B7280),
                                ),
                              ),
                            ],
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
                        'Total Transfer Units',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                      Text(
                        '$_totalTransferUnits ${_totalTransferUnits == 1 ? "unit" : "units"}',
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Right Card 1: Transfer Cargo Summary
  Widget _buildSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.inventory_2_outlined,
            title: 'Transfer Cargo Summary',
            subtitle: 'Overview of items in this transfer.',
          ),
          const SizedBox(height: 18),

          _buildSummaryRow('Line Items', '$_totalStylesCount'),
          const Divider(height: 20, color: Color(0xFFF1F5F9)),
          _buildSummaryRow(
            'Total Units',
            '$_totalTransferUnits ${_totalTransferUnits == 1 ? "unit" : "units"}',
          ),
          const Divider(height: 20, color: Color(0xFFF1F5F9)),
          _buildSummaryRow(
            'Estimated Cargo Value',
            _formatCurrency(_totalEstimatedCargoValue),
          ),
          const Divider(height: 20, color: Color(0xFFF1F5F9)),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Logistics Carriage Priority',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Text(
                  'Not selected',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
      ],
    );
  }

  // Right Card 2: AI Audit Insights
  Widget _buildAiInsightsCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Text(
                'AI AUDIT INSIGHTS',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFB45309),
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'ThreadStock AI will analyze demand spikes and recommend inter-location rebalancing once inventory transfers and sales history are established.',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              height: 1.45,
              color: const Color(0xFF451A03),
            ),
          ),
          const SizedBox(height: 14),
          Tooltip(
            message:
                'AI rebalancing insights activate once 30+ transfer orders are logged.',
            child: OutlinedButton(
              onPressed: null,
              style: OutlinedButton.styleFrom(
                disabledForegroundColor: const Color(0xFF9CA3AF),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
                backgroundColor: const Color(0xFFF9FAFB),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('View AI Insights →'),
            ),
          ),
        ],
      ),
    );
  }

  // Right Card 3: Shipping & Approval (Vertical Stepper)
  Widget _buildShippingApprovalCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            icon: Icons.local_shipping_outlined,
            title: 'Shipping & Approval',
            subtitle: 'Review and initiate the stock transfer.',
          ),
          const SizedBox(height: 20),

          // Stepper Items (ThreadStock real 3-stage transfer lifecycle)
          _buildStepRow(
            number: '1',
            title: 'Draft Staged',
            subtitle: 'Create and verify transfer manifest items',
            isCompletedOrActive: true,
            isLast: false,
          ),
          _buildStepRow(
            number: '2',
            title: 'In Transit',
            subtitle: 'Dispatched to destination location',
            isCompletedOrActive: false,
            isLast: false,
          ),
          _buildStepRow(
            number: '3',
            title: 'Delivered & Received',
            subtitle: 'Inbound verification and stock receipt',
            isCompletedOrActive: false,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildStepRow({
    required String number,
    required String title,
    required String subtitle,
    required bool isCompletedOrActive,
    required bool isLast,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: isCompletedOrActive
                      ? const Color(0xFFD97706)
                      : Colors.white,
                  shape: BoxShape.circle,
                  border: isCompletedOrActive
                      ? null
                      : Border.all(color: const Color(0xFFD1D5DB)),
                ),
                alignment: Alignment.center,
                child: Text(
                  number,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isCompletedOrActive
                        ? Colors.white
                        : const Color(0xFF6B7280),
                  ),
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 1.5,
                    color: const Color(0xFFE5E7EB),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Common UI Helpers
  Widget _buildCardHeader({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: const Color(0xFFFBF4EB),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: const Color(0xFFB45309)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              Text(
                subtitle,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }

  Widget _buildFieldLabel(String label, {bool isRequired = false}) {
    return RichText(
      text: TextSpan(
        text: label,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF374151),
        ),
        children: [
          if (isRequired)
            const TextSpan(
              text: ' *',
              style: TextStyle(
                color: Color(0xFFDC2626),
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDropdown({
    Key? key,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: Color(0xFF6B7280),
          ),
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF1F2937),
            fontWeight: FontWeight.w500,
          ),
          items: items.map((it) {
            return DropdownMenuItem<String>(value: it, child: Text(it));
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}
