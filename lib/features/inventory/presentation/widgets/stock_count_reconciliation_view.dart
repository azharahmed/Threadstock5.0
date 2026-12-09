import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../data/stock_count_repository.dart';
import '../../domain/models/stock_count.dart';
import '../../domain/models/stock_count_line.dart';

class StockCountReconciliationView extends StatefulWidget {
  final VoidCallback? onBack;
  final VoidCallback? onReconciliationCompleted;
  final StockCountRepository? repository;
  final String? businessId;
  final String? locationId;
  final String? countId;

  const StockCountReconciliationView({
    super.key,
    this.onBack,
    this.onReconciliationCompleted,
    this.repository,
    this.businessId,
    this.locationId,
    this.countId,
  });

  @override
  State<StockCountReconciliationView> createState() =>
      _StockCountReconciliationViewState();
}

class _StockCountReconciliationViewState
    extends State<StockCountReconciliationView> {
  late final StockCountRepository _stockCountRepo =
      widget.repository ?? StockCountRepository();

  int _loadGeneration = 0;
  int _operationGeneration = 0;
  int? _activeOperationId;
  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _isResolvingUncertainOutcome = false;
  bool _hasUnresolvedOutcome = false;
  String? _unresolvedAction;
  String? _unresolvedOutcomeMessage;
  String? _errorMessage;

  List<StockCount> _pendingCounts = [];
  StockCount? _selectedCount;
  List<StockCountLine> _lines = [];

  final Map<String, int> _reconciledQuantities = {};
  final Map<String, String> _quantityErrors = {};
  final Map<String, String> _reconcileNotes = {};
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPendingCounts();
  }

  @override
  void didUpdateWidget(covariant StockCountReconciliationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId != oldWidget.businessId ||
        widget.locationId != oldWidget.locationId ||
        widget.countId != oldWidget.countId) {
      _loadGeneration++;
      _operationGeneration++;
      _activeOperationId = null;
      setState(() {
        _pendingCounts = [];
        _selectedCount = null;
        _lines = [];
        _reconciledQuantities.clear();
        _quantityErrors.clear();
        _reconcileNotes.clear();
        _errorMessage = null;
        _isLoading = true;
        _isSubmitting = false;
        _isResolvingUncertainOutcome = false;
        _hasUnresolvedOutcome = false;
        _unresolvedAction = null;
        _unresolvedOutcomeMessage = null;
      });
      _loadPendingCounts();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? _resolveTargetLocationId() {
    if (widget.locationId != null) {
      final loc = widget.locationId!.trim();
      if (loc == 'all' || loc == 'All Locations' || loc == 'none' || loc.isEmpty) {
        return null;
      }
      return loc;
    }
    final serviceLoc = CurrentBusinessService.instance.currentInventoryLocationId.trim();
    if (serviceLoc == 'all' || serviceLoc == 'All Locations' || serviceLoc == 'none' || serviceLoc.isEmpty) {
      return null;
    }
    return serviceLoc;
  }

  Future<void> _loadPendingCounts([int? gen]) async {
    final targetGen = gen ?? ++_loadGeneration;
    if (_hasUnresolvedOutcome || _isResolvingUncertainOutcome) {
      // Ordinary refresh cannot bypass unresolved-outcome protection or wipe preserved recount inputs
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final targetBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final targetLocId = _resolveTargetLocationId();

    try {
      final submitted = await _stockCountRepo.getStockCounts(
        businessId: targetBizId,
        locationId: targetLocId,
        status: 'submitted',
      );
      final inReconcile = await _stockCountRepo.getStockCounts(
        businessId: targetBizId,
        locationId: targetLocId,
        status: 'in_reconciliation',
      );

      if (!mounted || targetGen != _loadGeneration) return;

      final seen = <String>{};
      final combined = <StockCount>[];
      for (final c in [...submitted, ...inReconcile]) {
        if (seen.add(c.id)) {
          combined.add(c);
        }
      }

      _pendingCounts = combined;
      if (_pendingCounts.isNotEmpty) {
        if (widget.countId != null) {
          _selectedCount = _pendingCounts.firstWhere(
            (c) => c.id == widget.countId,
            orElse: () => _pendingCounts.first,
          );
        } else {
          _selectedCount = _pendingCounts.first;
        }
        await _loadCountLines(_selectedCount!.id, targetGen);
      } else {
        _selectedCount = null;
        _lines = [];
      }

      if (mounted && targetGen == _loadGeneration) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted && targetGen == _loadGeneration) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadCountLines(String countId, [int? gen]) async {
    final targetGen = gen ?? _loadGeneration;
    try {
      final list = await _stockCountRepo.getStockCountLines(countId: countId);
      if (!mounted) return;
      if (targetGen != _loadGeneration) return;
      if (_selectedCount == null || _selectedCount!.id != countId) return;

      _reconciledQuantities.clear();
      _quantityErrors.clear();
      _reconcileNotes.clear();
      for (final line in list) {
        // Reconciled quantity defaults to existing reconciled_qty ?? counted_qty
        final r = line.reconciledQty ?? line.countedQty;
        if (r != null) {
          _reconciledQuantities[line.variantId] = r;
        }
        if (line.reason != null) {
          _reconcileNotes[line.variantId] = line.reason!;
        }
      }
      if (mounted && targetGen == _loadGeneration && _selectedCount?.id == countId) {
        setState(() => _lines = list);
      }
    } catch (e) {
      if (mounted && targetGen == _loadGeneration && _selectedCount?.id == countId) {
        setState(() {
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _finalizeReconciliation() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedCount == null || _isSubmitting || _activeOperationId != null) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;

    if (_quantityErrors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot finalize: please resolve all invalid quantity errors first.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedCountNumber = _selectedCount!.countNumber;
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Physical Count Reconciliation'),
        content: const Text(
          'This will finalize the count session, update available balances server-side with concurrency safety, update last_counted_at, and post immutable reconciliation ledger entries. Proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Review Lines'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Finalize & Post'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (!mounted) return;

    final currentBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final currentLocId = _resolveTargetLocationId();
    if (currentBizId != capturedBizId || currentLocId != capturedLocId) return;
    if (_selectedCount == null || _selectedCount!.id != capturedCountId) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;
    if (!AuthorizationService.instance.can('inventory.adjust')) return;
    if (_isSubmitting || _activeOperationId != null) return;
    if (_loadGeneration != capturedGen) return;

    setState(() {
      _isSubmitting = true;
      _activeOperationId = capturedOpId;
    });

    final List<Map<String, dynamic>> linesPayload = [];
    for (final l in _lines) {
      final rQty = _reconciledQuantities[l.variantId];
      if (rQty != null) {
        if (rQty < 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Invalid quantity for ${l.productName ?? l.variantSku ?? 'item'}: cannot be negative.',
              ),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
          setState(() {
            _isSubmitting = false;
            _activeOperationId = null;
          });
          return;
        }
        linesPayload.add({
          'variant_id': l.variantId,
          'reconciled_qty': rQty,
          if (_reconcileNotes[l.variantId] != null &&
              _reconcileNotes[l.variantId]!.trim().isNotEmpty)
            'reason': _reconcileNotes[l.variantId]!.trim()
          else if (l.reason != null && l.reason!.trim().isNotEmpty)
            'reason': l.reason!.trim(),
        });
      }
    }

    try {
      final res = await _stockCountRepo.completeStockCount(
        countId: capturedCountId,
        reconciledLines: linesPayload.isNotEmpty ? linesPayload : null,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isSuccess = res['success'] == true &&
          res['status'] == 'completed' &&
          res['count_id'] is String &&
          res['count_id'] == capturedCountId;
      final isExplicitFailure = res['success'] == false;

      if (isSuccess) {
        final countNumber = (res['count_number'] is String &&
                (res['count_number'] as String).trim().isNotEmpty)
            ? (res['count_number'] as String).trim()
            : capturedCountNumber;

        final rawLines = res['lines_reconciled'];
        final rawAdjustments = res['ledger_adjustments_posted'];

        final bool hasValidNumbers = rawLines is int &&
            rawLines >= 0 &&
            rawAdjustments is int &&
            rawAdjustments >= 0;

        final String successMessage = hasValidNumbers
            ? 'Stock count $countNumber finalized: '
                '$rawLines lines reconciled, '
                '$rawAdjustments ledger adjustment${rawAdjustments == 1 ? '' : 's'} posted.'
            : 'Stock count $countNumber finalized successfully.';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 4),
          ),
        );
        widget.onReconciliationCompleted?.call();
        await _loadPendingCounts();
      } else if (isExplicitFailure) {
        final message = res['message'] as String? ??
            res['error'] as String? ??
            'Finalization rejected by server.';
        final rawConflicts = res['conflicts'];
        final conflictCount = (res['conflict_count'] as num?)?.toInt() ??
            (rawConflicts is List ? rawConflicts.length : 0);
        final details = conflictCount > 0
            ? ' ($conflictCount ${conflictCount == 1 ? 'item needs' : 'items need'} review)'
            : '';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$message$details'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 5),
          ),
        );
        if ((conflictCount > 0 || res['reconciliation_required'] == true) &&
            _selectedCount != null &&
            _selectedCount!.id == capturedCountId) {
          await _loadCountLines(capturedCountId, capturedGen);
        }
      } else {
        // Malformed, unverified, or identity-mismatched response:
        // Do NOT call _loadCountLines (which would clear entered quantities/notes/errors).
        // Preserve entered quantities, notes, and validation state.
        // Reuse guarded exact-ID recovery to verify authoritative server state.
        await _resolveUncertainFinalization(
          capturedBizId: capturedBizId,
          capturedLocId: capturedLocId,
          capturedCountId: capturedCountId,
          capturedOpId: capturedOpId,
          capturedGen: capturedGen,
          capturedCountNumber: capturedCountNumber,
          error: 'Malformed or unverified response from server: $res',
        );
      }
    } catch (e) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isDefiniteRejection = e.toString().contains('inventory.adjust') ||
          e.toString().contains('42501') ||
          e.toString().contains('Access Denied');

      if (isDefiniteRejection) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Reconciliation Failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 5),
          ),
        );
        return;
      }

      // Potentially committed mutation lost its response: run guarded fresh read
      await _resolveUncertainFinalization(
        capturedBizId: capturedBizId,
        capturedLocId: capturedLocId,
        capturedCountId: capturedCountId,
        capturedOpId: capturedOpId,
        capturedGen: capturedGen,
        capturedCountNumber: capturedCountNumber,
        error: e,
      );
    } finally {
      if (mounted &&
          _activeOperationId == capturedOpId &&
          !_hasUnresolvedOutcome &&
          !_isResolvingUncertainOutcome) {
        setState(() {
          _isSubmitting = false;
          _activeOperationId = null;
        });
      }
    }
  }

  Future<void> _resolveUncertainFinalization({
    required String? capturedBizId,
    required String? capturedLocId,
    required String capturedCountId,
    required int capturedOpId,
    required int capturedGen,
    required String capturedCountNumber,
    required Object error,
  }) async {
    setState(() {
      _isResolvingUncertainOutcome = true;
      _isSubmitting = true;
      _unresolvedAction = 'finalization';
    });

    try {
      final serverCount = await _stockCountRepo.getStockCountById(
        countId: capturedCountId,
        businessId: capturedBizId,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      // If record is absent, inaccessible, or null, do NOT interpret as finalization failure!
      if (serverCount == null) {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'finalization';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Finalization outcome is uncertain. The count record could not be verified on the server ($error). Entered recount overrides are preserved.';
        });
        return;
      }

      // Handle verified statuses explicitly:
      if (serverCount.status == 'completed') {
        // Server committed finalization!
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} finalized successfully.',
            ),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 4),
          ),
        );
        widget.onReconciliationCompleted?.call();
        await _loadPendingCounts(capturedGen);
      } else if (serverCount.status == 'cancelled') {
        // Authoritative terminal state: cancelled
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} is cancelled and locked.',
            ),
            backgroundColor: const Color(0xFF6B7280),
          ),
        );
      } else if (serverCount.status == 'submitted' ||
          serverCount.status == 'in_reconciliation') {
        // Eligible nonterminal state: refresh relevant header/lines before enabling operator decision.
        // Preserve entered values separately while resolving!
        final savedQuantities = Map<String, int>.from(_reconciledQuantities);
        final savedNotes = Map<String, String>.from(_reconcileNotes);
        final savedErrors = Map<String, String>.from(_quantityErrors);

        // Keep recovery locked until authoritative line refresh succeeds:
        // Retain operation ownership, resolving state, and mutation locks while fetching count lines.
        // Do not clear _activeOperationId, _isSubmitting, or unresolved protection before the read completes.
        List<StockCountLine> refreshedLines;
        try {
          refreshedLines = await _stockCountRepo.getStockCountLines(countId: serverCount.id);
        } catch (lineErr) {
          if (!mounted ||
              _activeOperationId != capturedOpId ||
              _loadGeneration != capturedGen) {
            return;
          }
          setState(() {
            _hasUnresolvedOutcome = true;
            _unresolvedAction = 'finalization';
            _isResolvingUncertainOutcome = false;
            _isSubmitting = false;
            _unresolvedOutcomeMessage =
                'Finalization was not recorded on server; count remains in reconciliation, but authoritative lines could not be refreshed ($lineErr). Entered recount overrides are preserved.';
          });
          return;
        }

        // After successful refresh:
        // 1. Revalidate context, count identity, and operation ownership.
        if (!mounted ||
            _activeOperationId != capturedOpId ||
            _loadGeneration != capturedGen) {
          return;
        }
        final currentBizId = widget.businessId ??
            CurrentBusinessService.instance.currentBusinessId;
        final currentLocId = _resolveTargetLocationId();
        if (currentBizId != capturedBizId || currentLocId != capturedLocId) {
          return;
        }

        // 2. Restore preserved operator inputs for review.
        // 3. Then release recovery locks.
        setState(() {
          _selectedCount = serverCount;
          _lines = refreshedLines;
          _reconciledQuantities.clear();
          _reconcileNotes.clear();
          _quantityErrors.clear();
          for (final line in refreshedLines) {
            if (line.reconciledQty != null) {
              _reconciledQuantities[line.variantId] = line.reconciledQty!;
            } else if (line.countedQty != null) {
              _reconciledQuantities[line.variantId] = line.countedQty!;
            }
            if (line.reason != null) {
              _reconcileNotes[line.variantId] = line.reason!;
            }
          }
          _reconciledQuantities.addAll(savedQuantities);
          _reconcileNotes.addAll(savedNotes);
          _quantityErrors.addAll(savedErrors);

          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Finalization was not recorded; session remains in reconciliation. Entered recount overrides have been preserved for review.',
            ),
            backgroundColor: Color(0xFFD97706),
          ),
        );
      } else {
        // Unexpected or malformed status: keep outcome unresolved!
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'finalization';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Stock count ${serverCount.countNumber} returned unexpected status "${serverCount.status}". Finalization outcome remains unresolved. Entered overrides are preserved.';
        });
      }
    } catch (readErr) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }
      setState(() {
        _hasUnresolvedOutcome = true;
        _unresolvedAction = 'finalization';
        _isResolvingUncertainOutcome = false;
        _isSubmitting = false;
        _unresolvedOutcomeMessage =
            'Finalization outcome is uncertain due to a network interruption ($error). Server status could not be verified ($readErr). Entered recount overrides are preserved.';
      });
    }
  }

  Future<void> _retryResolveFinalizationOutcome() async {
    if (_selectedCount == null || _isResolvingUncertainOutcome) return;
    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = _activeOperationId ?? ++_operationGeneration;
    _activeOperationId = capturedOpId;
    final capturedGen = _loadGeneration;

    await _resolveUncertainFinalization(
      capturedBizId: capturedBizId,
      capturedLocId: capturedLocId,
      capturedCountId: capturedCountId,
      capturedOpId: capturedOpId,
      capturedGen: capturedGen,
      capturedCountNumber: _selectedCount!.countNumber,
      error: 'Manual retry check',
    );
  }

  Future<void> _retryResolveCancellationOutcome() async {
    if (_selectedCount == null || _isResolvingUncertainOutcome) return;
    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = _activeOperationId ?? ++_operationGeneration;
    _activeOperationId = capturedOpId;
    final capturedGen = _loadGeneration;

    await _resolveUncertainReconciliationCancellation(
      capturedBizId: capturedBizId,
      capturedLocId: capturedLocId,
      capturedCountId: capturedCountId,
      capturedOpId: capturedOpId,
      capturedGen: capturedGen,
      error: 'Manual retry check',
    );
  }

  Future<void> _retryResolveUncertainOutcome() async {
    if (_unresolvedAction == 'cancellation') {
      await _retryResolveCancellationOutcome();
    } else {
      await _retryResolveFinalizationOutcome();
    }
  }

  Future<void> _submitRecount() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedCount == null || _isSubmitting || _activeOperationId != null) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;

    if (_quantityErrors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot submit recount: please resolve all invalid quantity errors first.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    final currentBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final currentLocId = _resolveTargetLocationId();
    if (currentBizId != capturedBizId || currentLocId != capturedLocId) return;

    setState(() {
      _isSubmitting = true;
      _activeOperationId = capturedOpId;
    });

    try {
      final linesPayload = <Map<String, dynamic>>[];
      for (final l in _lines) {
        final rQty = _reconciledQuantities[l.variantId];
        if (rQty != null) {
          linesPayload.add({
            'variant_id': l.variantId,
            'counted_qty': rQty,
            if (_reconcileNotes[l.variantId] != null &&
                _reconcileNotes[l.variantId]!.trim().isNotEmpty)
              'reason': _reconcileNotes[l.variantId]!.trim(),
          });
        }
      }

      final res = await _stockCountRepo.submitStockCount(
        countId: capturedCountId,
        lines: linesPayload,
      );

      final nextBizId = widget.businessId ??
          CurrentBusinessService.instance.currentBusinessId;
      final nextLocId = _resolveTargetLocationId();

      if (!mounted ||
          nextBizId != capturedBizId ||
          nextLocId != capturedLocId ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isSuccess = res['success'] == true &&
          (res['status'] == 'submitted' || res['status'] == 'in_reconciliation') &&
          (res['count_id'] is String && res['count_id'] == capturedCountId);

      if (!isSuccess) {
        final err = res['error'] ??
            res['message'] ??
            'Recount submission rejected: server returned an invalid or unsuccessful response.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Recount submission failed: $err'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 5),
          ),
        );
        return;
      }

      final rawProcessed = res['lines_processed'];
      final processedMsg = (rawProcessed is int && rawProcessed >= 0)
          ? ' ($rawProcessed lines processed)'
          : '';

      if (res['status'] == 'submitted') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              processedMsg.isNotEmpty
                  ? 'Recount submitted successfully for reconciliation$processedMsg.'
                  : 'Recount submitted successfully for reconciliation.',
            ),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 4),
          ),
        );
        await _loadPendingCounts();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Partial recount submitted: items still require review$processedMsg.',
            ),
            backgroundColor: const Color(0xFFD97706),
            duration: const Duration(seconds: 4),
          ),
        );
        await _loadCountLines(capturedCountId, capturedGen);
      }
    } catch (e) {
      if (mounted &&
          _activeOperationId == capturedOpId &&
          _selectedCount?.id == capturedCountId &&
          _loadGeneration == capturedGen) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Recount Submission Failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } finally {
      if (mounted && _activeOperationId == capturedOpId) {
        setState(() {
          _isSubmitting = false;
          _activeOperationId = null;
        });
      }
    }
  }

  Future<void> _cancelFromReconciliation() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedCount == null || _isSubmitting || _activeOperationId != null) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Cancel Stock Count',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to cancel this stock count? This action cannot be undone.',
          style: GoogleFonts.inter(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Back'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Count Session'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (!mounted) return;

    final currentBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final currentLocId = _resolveTargetLocationId();
    if (currentBizId != capturedBizId || currentLocId != capturedLocId) return;
    if (_selectedCount == null || _selectedCount!.id != capturedCountId) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;
    if (!AuthorizationService.instance.can('inventory.adjust')) return;
    if (_isSubmitting || _activeOperationId != null) return;
    if (_loadGeneration != capturedGen) return;

    setState(() {
      _isSubmitting = true;
      _activeOperationId = capturedOpId;
    });

    try {
      final res = await _stockCountRepo.cancelStockCount(
        countId: capturedCountId,
        reason: 'Cancelled from reconciliation view',
      );
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isSuccess = res['success'] == true &&
          res['status'] == 'cancelled' &&
          (res['count_id'] is String && res['count_id'] == capturedCountId);

      if (!isSuccess) {
        final err = res['error'] ??
            res['message'] ??
            'Cancellation rejected: server returned an invalid or unsuccessful response.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel count: $err'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      final countNum = (res['count_number'] is String &&
              (res['count_number'] as String).trim().isNotEmpty)
          ? (res['count_number'] as String).trim()
          : (_selectedCount?.countNumber ?? '');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stock count $countNum cancelled.',
          ),
          backgroundColor: const Color(0xFF6B7280),
        ),
      );
      await _loadPendingCounts();
    } catch (e) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isDefiniteRejection = e.toString().contains('inventory.adjust') ||
          e.toString().contains('42501') ||
          e.toString().contains('Access Denied');

      if (isDefiniteRejection) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel count: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      await _resolveUncertainReconciliationCancellation(
        capturedBizId: capturedBizId,
        capturedLocId: capturedLocId,
        capturedCountId: capturedCountId,
        capturedOpId: capturedOpId,
        capturedGen: capturedGen,
        error: e,
      );
    } finally {
      if (mounted &&
          _activeOperationId == capturedOpId &&
          !_hasUnresolvedOutcome &&
          !_isResolvingUncertainOutcome) {
        setState(() {
          _isSubmitting = false;
          _activeOperationId = null;
        });
      }
    }
  }

  Future<void> _resolveUncertainReconciliationCancellation({
    required String? capturedBizId,
    required String? capturedLocId,
    required String capturedCountId,
    required int capturedOpId,
    required int capturedGen,
    required Object error,
  }) async {
    setState(() {
      _isResolvingUncertainOutcome = true;
      _isSubmitting = true;
    });

    try {
      final serverCount = await _stockCountRepo.getStockCountById(
        countId: capturedCountId,
        businessId: capturedBizId,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }
      final currentBizId = widget.businessId ??
          CurrentBusinessService.instance.currentBusinessId;
      final currentLocId = _resolveTargetLocationId();
      if (currentBizId != capturedBizId || currentLocId != capturedLocId) {
        return;
      }

      if (serverCount == null) {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'cancellation';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Cancellation outcome is uncertain. The count record could not be verified on the server ($error). Mutation controls are locked.';
        });
        return;
      }

      if (serverCount.status == 'cancelled') {
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} cancelled (verified on server).',
            ),
            backgroundColor: const Color(0xFF6B7280),
          ),
        );
        await _loadPendingCounts(capturedGen);
      } else if (serverCount.status == 'completed') {
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} is already completed on server.',
            ),
            backgroundColor: const Color(0xFF059669),
          ),
        );
        await _loadPendingCounts(capturedGen);
      } else if (serverCount.status == 'submitted' ||
          serverCount.status == 'in_reconciliation') {
        final savedQuantities = Map<String, int>.from(_reconciledQuantities);
        final savedNotes = Map<String, String>.from(_reconcileNotes);
        final savedErrors = Map<String, String>.from(_quantityErrors);

        List<StockCountLine> refreshedLines;
        try {
          refreshedLines = await _stockCountRepo.getStockCountLines(countId: serverCount.id);
        } catch (lineErr) {
          if (!mounted ||
              _activeOperationId != capturedOpId ||
              _loadGeneration != capturedGen) {
            return;
          }
          setState(() {
            _hasUnresolvedOutcome = true;
            _unresolvedAction = 'cancellation';
            _isResolvingUncertainOutcome = false;
            _isSubmitting = false;
            _unresolvedOutcomeMessage =
                'Cancellation was not recorded on server; count remains in reconciliation, but authoritative lines could not be refreshed ($lineErr). Entered recount overrides are preserved.';
          });
          return;
        }

        if (!mounted ||
            _activeOperationId != capturedOpId ||
            _loadGeneration != capturedGen) {
          return;
        }
        final checkBizId = widget.businessId ??
            CurrentBusinessService.instance.currentBusinessId;
        final checkLocId = _resolveTargetLocationId();
        if (checkBizId != capturedBizId || checkLocId != capturedLocId) {
          return;
        }

        setState(() {
          _selectedCount = serverCount;
          _lines = refreshedLines;
          _reconciledQuantities.clear();
          _reconcileNotes.clear();
          _quantityErrors.clear();
          for (final line in refreshedLines) {
            if (line.reconciledQty != null) {
              _reconciledQuantities[line.variantId] = line.reconciledQty!;
            } else if (line.countedQty != null) {
              _reconciledQuantities[line.variantId] = line.countedQty!;
            }
            if (line.reason != null) {
              _reconcileNotes[line.variantId] = line.reason!;
            }
          }
          _reconciledQuantities.addAll(savedQuantities);
          _reconcileNotes.addAll(savedNotes);
          _quantityErrors.addAll(savedErrors);

          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cancellation was not recorded; session remains in reconciliation. Entered recount overrides have been preserved for review.',
            ),
            backgroundColor: Color(0xFFD97706),
          ),
        );
      } else {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'cancellation';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Stock count ${serverCount.countNumber} returned unexpected status "${serverCount.status}". Cancellation outcome remains unresolved. Entered overrides are preserved.';
        });
      }
    } catch (readErr) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }
      setState(() {
        _hasUnresolvedOutcome = true;
        _unresolvedAction = 'cancellation';
        _isResolvingUncertainOutcome = false;
        _isSubmitting = false;
        _unresolvedOutcomeMessage =
            'Cancellation outcome is uncertain due to a network interruption ($error). Server status could not be verified ($readErr). Mutation controls are locked.';
      });
    }
  }

  List<StockCountLine> get _filteredLines {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return _lines;
    return _lines.where((l) {
      final sku = (l.variantSku ?? '').toLowerCase();
      final name = (l.productName ?? '').toLowerCase();
      return sku.contains(q) || name.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(60),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: Color(0xFFDC2626),
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                'Failed to load count data',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const ValueKey('stock_count_reconciliation_retry_btn'),
                onPressed: _loadPendingCounts,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    final isTerminal = _selectedCount != null &&
        (_selectedCount!.status == 'completed' ||
            _selectedCount!.status == 'cancelled');
    final isInReconciliation = _selectedCount?.status == 'in_reconciliation';
    final hasRecountLines = _lines.any((l) => l.status == 'requires_recount');

    final totalLines = _lines.length;
    final discrepantLines = _lines.where((l) {
      final r = _reconciledQuantities[l.variantId];
      return r != null && r != l.expectedQty;
    }).length;
    final matchedLines = _lines.where((l) {
      final r = _reconciledQuantities[l.variantId];
      return r != null && r == l.expectedQty;
    }).length;
    int netVariance = 0;
    for (final l in _lines) {
      final r = _reconciledQuantities[l.variantId];
      if (r != null) {
        netVariance += (r - l.expectedQty);
      }
    }

    return Container(
      color: const Color(0xFFF9FAFB),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isCompact = constraints.maxWidth < 900;
              final titleWidget = Row(
                children: [
                  if (widget.onBack != null) ...[
                    IconButton(
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: 'Back',
                      color: const Color(0xFF374151),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Stock Count Reconciliation',
                          style: GoogleFonts.inter(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _selectedCount != null
                              ? 'Reconciling Count ${_selectedCount!.countNumber} • Location: ${_selectedCount!.locationName ?? 'Store'} • Status: ${_selectedCount!.status}'
                              : 'No pending stock count submissions awaiting reconciliation.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final actionWidgets = [
                if (_selectedCount != null) ...[
                  OutlinedButton(
                    onPressed: _loadPendingCounts,
                    child: const Text('Refresh'),
                  ),
                  if (!isTerminal) ...[
                    OutlinedButton.icon(
                      key: const ValueKey(
                          'stock_count_reconciliation_cancel_btn'),
                      onPressed: (_isSubmitting ||
                              _hasUnresolvedOutcome ||
                              _isResolvingUncertainOutcome ||
                              !canAdjust)
                          ? null
                          : _cancelFromReconciliation,
                      icon: const Icon(Icons.cancel_outlined, size: 16),
                      label: const Text('Cancel Session'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                  if (!isTerminal && (isInReconciliation || hasRecountLines)) ...[
                    ElevatedButton.icon(
                      key: const ValueKey(
                          'stock_count_reconciliation_recount_btn'),
                      onPressed: (_isSubmitting ||
                              _hasUnresolvedOutcome ||
                              _isResolvingUncertainOutcome ||
                              !canAdjust)
                          ? null
                          : _submitRecount,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.replay_rounded, size: 16),
                      label: const Text('Submit Recount'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                  if (!isTerminal) ...[
                    GestureDetector(
                      onTap: (!canAdjust &&
                              !_isSubmitting &&
                              !_hasUnresolvedOutcome &&
                              !_isResolvingUncertainOutcome)
                          ? () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Access Denied: You do not have inventory.adjust permission.',
                                  ),
                                  backgroundColor: Color(0xFFDC2626),
                                ),
                              );
                            }
                          : null,
                      child: ElevatedButton.icon(
                        key: const ValueKey(
                            'stock_count_reconciliation_finalize_btn'),
                        onPressed: (_isSubmitting ||
                                _hasUnresolvedOutcome ||
                                _isResolvingUncertainOutcome ||
                                !canAdjust ||
                                hasRecountLines)
                            ? null
                            : _finalizeReconciliation,
                        icon: _isSubmitting
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 16,
                              ),
                        label: const Text('Apply Adjustments & Finalize'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF181513),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ];

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleWidget,
                    if (actionWidgets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: actionWidgets,
                      ),
                    ],
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: titleWidget),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: actionWidgets,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          if (_hasUnresolvedOutcome) ...[
            Container(
              key: const ValueKey('reconciliation_unresolved_banner'),
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _unresolvedAction == 'cancellation'
                              ? 'Cancellation Outcome Unresolved'
                              : 'Finalization Outcome Unresolved',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _unresolvedOutcomeMessage ??
                              'A network interruption occurred. Please verify status before retrying.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    key: const ValueKey('reconciliation_check_status_retry_btn'),
                    onPressed: _isResolvingUncertainOutcome
                        ? null
                        : _retryResolveUncertainOutcome,
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text('Check Status'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (isTerminal) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFD1D5DB)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline_rounded,
                      size: 18, color: Color(0xFF4B5563)),
                  const SizedBox(width: 8),
                  Text(
                    'This stock count is ${_selectedCount!.status} and is locked from further mutations.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF374151),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (isInReconciliation || hasRecountLines) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 20, color: Color(0xFFB45309)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Reconciliation Conflict Detected: Discrepancies or intervening stock movements require recount. Review affected lines below and submit a recount.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (_selectedCount == null) ...[
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.inventory_rounded,
                      size: 64,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Count Pending Reconciliation',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Once an active physical count is submitted by inventory staff, it will appear here for management approval.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            // Metrics Row (Honest Data)
            LayoutBuilder(
              builder: (ctx, constraints) {
                final isCompact = constraints.maxWidth < 900;
                final card1 = _buildStatCard(
                  'Tracked Items',
                  '$totalLines SKUs',
                  Icons.inventory_2_outlined,
                  const Color(0xFF475569),
                );
                final card2 = _buildStatCard(
                  'Matched Items',
                  '$matchedLines SKUs',
                  Icons.check_circle_outline_rounded,
                  const Color(0xFF16A34A),
                );
                final card3 = _buildStatCard(
                  'Discrepant Items',
                  '$discrepantLines SKUs',
                  Icons.warning_amber_rounded,
                  const Color(0xFFDC2626),
                );
                final card4 = _buildStatCard(
                  'Net Quantity Variance',
                  '${netVariance > 0 ? '+' : ''}$netVariance units',
                  Icons.trending_up_rounded,
                  netVariance < 0
                      ? const Color(0xFFDC2626)
                      : (netVariance > 0
                          ? const Color(0xFF16A34A)
                          : const Color(0xFF6B7280)),
                );

                if (isCompact) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          card1,
                          const SizedBox(width: 12),
                          card2,
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          card3,
                          const SizedBox(width: 12),
                          card4,
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    card1,
                    const SizedBox(width: 12),
                    card2,
                    const SizedBox(width: 12),
                    card3,
                    const SizedBox(width: 12),
                    card4,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // Search Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  hintText: 'Search SKU or product name...',
                  prefixIcon: Icon(Icons.search, size: 18),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 12),

            // Discrepancy & Line Table
            Expanded(
              child: Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView.separated(
                  itemCount: _filteredLines.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: Color(0xFFF3F4F6)),
                  itemBuilder: (ctx, i) {
                    final line = _filteredLines[i];
                    final reconciled = _reconciledQuantities[line.variantId];
                    final fieldError = _quantityErrors[line.variantId];
                    final currentReason = _reconcileNotes[line.variantId] ?? line.reason;
                    final variance = reconciled != null
                        ? (reconciled - line.expectedQty)
                        : null;

                    return ThreadStockHoverRow(
                      child: ListTile(
                        isThreeLine: true,
                        tileColor: Colors.transparent,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                line.productName ?? 'Product',
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (line.status == 'requires_recount') ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: const Color(0xFFF59E0B)),
                                ),
                                child: Text(
                                  'Requires Recount',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SKU: ${line.variantSku ?? '-'} | Expected: ${line.expectedQty} | Physically Counted: ${line.countedQty ?? 'Uncounted'}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                            if (currentReason != null &&
                                currentReason.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              InkWell(
                                key: ValueKey('edit_reason_${line.variantId}'),
                                onTap: (!isTerminal &&
                                        !_isSubmitting &&
                                        !_hasUnresolvedOutcome &&
                                        !_isResolvingUncertainOutcome &&
                                        canAdjust)
                                    ? () async {
                                        final capturedBizId = widget.businessId ??
                                            CurrentBusinessService.instance.currentBusinessId;
                                        final capturedLocId = _resolveTargetLocationId();
                                        final capturedCountId = _selectedCount?.id;
                                        final capturedLineId = line.id;
                                        final capturedVariantId = line.variantId;
                                        final capturedLoadGen = _loadGeneration;
                                        final capturedOpGen = _operationGeneration;

                                        final noteCtrl = TextEditingController(text: currentReason);
                                        final updated = await showDialog<String>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('Edit Reconciliation Reason'),
                                            content: TextField(
                                              controller: noteCtrl,
                                              autofocus: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Reason for variance / recount',
                                                border: OutlineInputBorder(),
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.of(ctx).pop(),
                                                child: const Text('Cancel'),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => Navigator.of(ctx).pop(noteCtrl.text.trim()),
                                                child: const Text('Save Reason'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (updated != null && mounted) {
                                          final currentBizId = widget.businessId ??
                                              CurrentBusinessService.instance.currentBusinessId;
                                          final currentLocId = _resolveTargetLocationId();
                                          final currentCanAdjust =
                                              AuthorizationService.instance.can('inventory.adjust');
                                          final isStillTerminal = _selectedCount == null ||
                                              _selectedCount!.status == 'completed' ||
                                              _selectedCount!.status == 'cancelled';
                                          final isStillBusy = _isSubmitting ||
                                              _hasUnresolvedOutcome ||
                                              _isResolvingUncertainOutcome ||
                                              _activeOperationId != null;

                                          if (currentBizId != capturedBizId ||
                                              currentLocId != capturedLocId ||
                                              _selectedCount?.id != capturedCountId ||
                                              _loadGeneration != capturedLoadGen ||
                                              _operationGeneration != capturedOpGen ||
                                              !_lines.any((l) =>
                                                  l.variantId == capturedVariantId &&
                                                  l.id == capturedLineId) ||
                                              !currentCanAdjust ||
                                              isStillTerminal ||
                                              isStillBusy) {
                                            // Discard stale edit without changing current context's notes
                                            return;
                                          }

                                          setState(() {
                                            _reconcileNotes[capturedVariantId] = updated;
                                          });
                                        }
                                      }
                                    : null,
                                child: Text(
                                  'Reason: $currentReason',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: fieldError != null
                                    ? const Color(0xFFFEE2E2)
                                    : (variance == null
                                        ? const Color(0xFFF3F4F6)
                                        : (variance == 0
                                            ? const Color(0xFFDCFCE7)
                                            : (variance < 0
                                                ? const Color(0xFFFEE2E2)
                                                : const Color(0xFFFEF3C7)))),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                fieldError != null
                                    ? 'Invalid'
                                    : (variance == null
                                        ? 'Uncounted'
                                        : 'Variance: ${variance > 0 ? '+' : ''}$variance'),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: fieldError != null
                                      ? const Color(0xFFDC2626)
                                      : (variance == null
                                          ? const Color(0xFF6B7280)
                                          : (variance == 0
                                              ? const Color(0xFF15803D)
                                              : (variance < 0
                                                  ? const Color(0xFFDC2626)
                                                  : const Color(0xFFD97706)))),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  fieldError ?? 'Approved Reconciled Qty',
                                  key: fieldError != null
                                      ? ValueKey('qty_error_${line.variantId}')
                                      : null,
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: fieldError != null
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: fieldError != null
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF6B7280),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                SizedBox(
                                  width: 76,
                                  height: 26,
                                  child: TextFormField(
                                    key: ValueKey(
                                      'qty_field_${_selectedCount?.id}_${line.variantId}',
                                    ),
                                    enabled: !isTerminal &&
                                        !_isSubmitting &&
                                        !_hasUnresolvedOutcome &&
                                        !_isResolvingUncertainOutcome &&
                                        canAdjust,
                                    initialValue: reconciled != null
                                        ? '$reconciled'
                                        : '',
                                    textAlign: TextAlign.center,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      signed: true,
                                      decimal: true,
                                    ),
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: fieldError != null
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF111827),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: '-',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 4,
                                        horizontal: 4,
                                      ),
                                      filled: fieldError != null,
                                      fillColor: fieldError != null
                                          ? const Color(0xFFFEF2F2)
                                          : null,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                        borderSide: BorderSide(
                                          color: fieldError != null
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD1D5DB),
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                        borderSide: BorderSide(
                                          color: fieldError != null
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD1D5DB),
                                          width: fieldError != null ? 1.5 : 1.0,
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                        borderSide: BorderSide(
                                          color: fieldError != null
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF181513),
                                          width: 1.5,
                                        ),
                                      ),
                                      isDense: true,
                                    ),
                                    onChanged: (val) {
                                      final trimmed = val.trim();
                                      if (trimmed.isEmpty) {
                                        setState(() {
                                          _quantityErrors.remove(line.variantId);
                                          _reconciledQuantities.remove(line.variantId);
                                        });
                                      } else {
                                        final parsed = int.tryParse(trimmed);
                                        if (parsed == null) {
                                          setState(() {
                                            _quantityErrors[line.variantId] =
                                                'Must be an integer';
                                            _reconciledQuantities.remove(line.variantId);
                                          });
                                        } else if (parsed < 0) {
                                          setState(() {
                                            _quantityErrors[line.variantId] =
                                                'Cannot be negative';
                                            _reconciledQuantities.remove(line.variantId);
                                          });
                                        } else {
                                          setState(() {
                                            _quantityErrors.remove(line.variantId);
                                            _reconciledQuantities[line.variantId] = parsed;
                                          });
                                        }
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatCard(
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
