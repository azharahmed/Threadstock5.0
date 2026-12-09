// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../data/transfers_repository.dart';
import '../../data/pending_transfer_operation_store.dart';

class TransferOrderItemData {
  TransferOrderItemData({
    this.lineId = '',
    required this.name,
    required this.sku,
    required this.variant,
    required this.requestedQty,
    required this.sentQty,
    this.receivedQty,
    this.recoveredQty = 0,
    required this.status,
    required this.imageAsset,
    this.isSelected = false,
  });

  final String lineId;
  final String name;
  final String sku;
  final String variant;
  final int requestedQty;
  final int sentQty;
  final int? receivedQty;
  final int recoveredQty;
  final String status;
  final String imageAsset;
  bool isSelected;

  int get shortage => sentQty - (receivedQty ?? 0) - recoveredQty;
}

class TransferOrderDetailView extends StatefulWidget {
  const TransferOrderDetailView({
    super.key,
    this.transferId = '',
    this.status = 'In Transit',
    this.sourceName = '',
    this.sourceDetails = '',
    this.destName = '',
    this.destDetails = '',
    this.approvalTime = '',
    this.approvedBy = '',
    this.dispatchTime = '',
    this.dispatchedVia = '',
    this.eta = '',
    this.etaStatus = '',
    this.carrier = '',
    this.trackingId = '',
    this.totalUnits = '',
    this.variantCount = '',
    this.totalValue = '',
    this.createdBy = '',
    this.createdOn = '',
    this.reference = '',
    this.hasDiscrepancy,
    this.discrepancyResolved,
    this.discrepancyResolvedAt,
    this.discrepancyResolvedBy,
    this.discrepancyResolutionNotes,
    this.initialItems,
    this.sourceLocationId,
    this.destinationLocationId,
    this.onTrackShipment,
    this.onReceiveTransfer,
    this.onPrintDocket,
    this.onCancelTransfer,
    this.onDispatchTransfer,
    this.repository,
  });

  final String transferId;
  final String status;
  final String sourceName;
  final String sourceDetails;
  final String destName;
  final String destDetails;
  final String approvalTime;
  final String approvedBy;
  final String dispatchTime;
  final String dispatchedVia;
  final String eta;
  final String etaStatus;
  final String carrier;
  final String trackingId;
  final String totalUnits;
  final String variantCount;
  final String totalValue;
  final String createdBy;
  final String createdOn;
  final String reference;
  final bool? hasDiscrepancy;
  final bool? discrepancyResolved;
  final String? discrepancyResolvedAt;
  final String? discrepancyResolvedBy;
  final String? discrepancyResolutionNotes;
  final List<TransferOrderItemData>? initialItems;
  final String? sourceLocationId;
  final String? destinationLocationId;
  final VoidCallback? onTrackShipment;
  final VoidCallback? onReceiveTransfer;
  final VoidCallback? onPrintDocket;
  final VoidCallback? onCancelTransfer;
  final VoidCallback? onDispatchTransfer;
  final TransfersRepository? repository;

  @override
  State<TransferOrderDetailView> createState() =>
      _TransferOrderDetailViewState();
}

class _TransferOrderDetailViewState extends State<TransferOrderDetailView> {
  TransfersRepository get _transfersRepo =>
      widget.repository ?? TransfersRepository.instance;
  bool _isActionInProgress = false;
  int _contextGeneration = 0;
  int _loadDetailsRequestId = 0;
  String? _sourceLocationId;
  String? _destinationLocationId;
  bool _isLoadingDetails = false;
  String? _detailsErrorMessage;
  bool _detailsRecordMissing = false;

  bool _hasLocationAccess(String? targetLocationId) {
    // Fail closed: Missing or null target location denies mutation eligibility until established
    if (targetLocationId == null || targetLocationId.trim().isEmpty) {
      return false;
    }
    final bizId = CurrentBusinessService.instance.currentBusinessId;
    if (bizId == null || bizId.trim().isEmpty) {
      return false;
    }

    // Delegate to established authoritative authorization service:
    // Follows Migration 057/070 (check_caller_location_access & require_location_access).
    // Uses tenant-scoped role/assignment evidence (Owner, all-location role, or selected-location role).
    // Never infers access from currentLocationId, inventory display filters, or "All Locations" selection.
    return AuthorizationService.instance.hasLocationAccess(
      targetLocationId,
      businessId: bizId,
    );
  }

  String get _discrepancyDisabledReason {
    if (_isLoadingDetails) {
      return 'Verifying authoritative transfer details and location eligibility...';
    }
    if (_detailsRecordMissing) {
      return 'Transfer details missing or inaccessible in current tenant.';
    }
    if (_detailsErrorMessage != null) {
      return 'Error loading transfer details: $_detailsErrorMessage';
    }
    if (!AuthorizationService.instance.can('transfers.manage')) {
      return 'Action unavailable: requires transfers.manage permission.';
    }
    if (_unresolvedOp != null || _hasForeignLock) {
      return 'Action locked: pending transfer operation in progress.';
    }
    final srcLoc = _sourceLocationId;
    final dstLoc = _destinationLocationId;
    if ((srcLoc == null || srcLoc.trim().isEmpty) &&
        (dstLoc == null || dstLoc.trim().isEmpty)) {
      return 'Action unavailable: transfer order has no valid source or destination location.';
    }
    final hasLoc = _hasLocationAccess(srcLoc) || _hasLocationAccess(dstLoc);
    if (!hasLoc) {
      return 'Action unavailable: your role is not assigned to the source or destination location.';
    }
    return '';
  }

  String get _recoveryDisabledReason {
    if (_isLoadingDetails) {
      return 'Verifying authoritative transfer details and location eligibility...';
    }
    if (_detailsRecordMissing) {
      return 'Transfer details missing or inaccessible in current tenant.';
    }
    if (_detailsErrorMessage != null) {
      return 'Error loading transfer details: $_detailsErrorMessage';
    }
    if (!AuthorizationService.instance.can('transfers.manage')) {
      return 'Recovery unavailable: requires transfers.manage permission.';
    }
    if (_hasForeignLock) {
      return 'Recovery locked: pending transfer operation in progress.';
    }
    final dstLoc = _destinationLocationId;
    if (dstLoc == null || dstLoc.trim().isEmpty) {
      return 'Recovery unavailable: transfer order has no valid destination location.';
    }
    if (!_hasLocationAccess(dstLoc)) {
      return 'Recovery unavailable: your role is not assigned to the destination location.';
    }
    return '';
  }

  bool get _canResolveDiscrepancy {
    if (_isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null) {
      return false;
    }
    final canManage = AuthorizationService.instance.can('transfers.manage') &&
        _unresolvedOp == null &&
        !_hasForeignLock;
    final hasLocAccess = _hasLocationAccess(_sourceLocationId) ||
        _hasLocationAccess(_destinationLocationId);
    return canManage && hasLocAccess;
  }

  bool get _canRecoverStock {
    if (_isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null) {
      return false;
    }
    final canManage = AuthorizationService.instance.can('transfers.manage') &&
        !_hasForeignLock;
    final hasLocAccess = _hasLocationAccess(_destinationLocationId);
    return canManage && hasLocAccess;
  }
  int _activeTabIndex = 0; // 0: Items (2), 1: Shipment, 2: Activity Log
  bool _selectAll = false;

  PendingTransferOperation? _unresolvedOp;
  bool _hasForeignLock = false;
  bool _isReconciling = false;
  String? _reconciliationMessage;

  String _currentStatus = 'In Transit';
  bool _hasDiscrepancy = false;
  bool _discrepancyResolved = false;
  String? _discrepancyResolvedAt;
  String? _discrepancyResolvedBy;
  String? _discrepancyResolutionNotes;
  List<Map<String, dynamic>> _rawLines = [];
  List<TransferOrderItemData> _items = [];

  void _checkUnresolvedOperation() {
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final tid = widget.transferId.trim();
    final uid = AuthService.instance.currentUser?.id ?? '';
    if (bizId.isNotEmpty && tid.isNotEmpty && uid.isNotEmpty) {
      _unresolvedOp = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: tid,
        businessId: bizId,
        userId: uid,
      );
      _hasForeignLock = PendingTransferOperationStore.instance.hasForeignUnresolvedLock(
        transferId: tid,
        businessId: bizId,
        userId: uid,
      );
    } else {
      _unresolvedOp = null;
      _hasForeignLock = false;
    }
  }

  Future<void> _reconcileUnresolvedOperation() async {
    final op = _unresolvedOp;
    if (op == null) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    final targetId = widget.transferId.trim();
    final uid = AuthService.instance.currentUser?.id ?? '';
    final locGen = CurrentBusinessService.instance.locationGeneration;
    final ctxGen = _contextGeneration;
    if (bizId.isEmpty || targetId.isEmpty || uid.isEmpty) return;

    setState(() {
      _isReconciling = true;
      _reconciliationMessage = null;
    });

    try {
      final details = await _transfersRepo.getTransferDetails(
        transferId: targetId,
        businessId: bizId,
      );

      if (!mounted ||
          CurrentBusinessService.instance.currentBusinessId != bizId ||
          AuthService.instance.currentUser?.id != uid ||
          CurrentBusinessService.instance.locationGeneration != locGen ||
          _contextGeneration != ctxGen ||
          widget.transferId.trim() != targetId) {
        return;
      }

      if (details == null) {
        setState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Reconciliation check: Transfer record not found or inaccessible.';
        });
        return;
      }

      final serverStatus = details['status']?.toString().toLowerCase() ?? '';
      bool confirmed = false;

      if (op.operationType == 'cancel') {
        if (serverStatus == 'cancelled') {
          confirmed = true;
        }
      } else if (op.operationType == 'ship') {
        if (serverStatus == 'in_transit' ||
            serverStatus == 'received' ||
            serverStatus == 'completed') {
          confirmed = true;
        }
      } else if (op.operationType == 'receive') {
        final payloadLines = (op.payload['lines'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final rawLines = details['lines'] as List? ?? [];
        bool allMatch = payloadLines.isNotEmpty;
        for (final pl in payloadLines) {
          final targetLineId = pl['line_id']?.toString();
          final targetQty = pl['received_quantity'] as int?;
          if (targetLineId == null || targetQty == null) continue;

          final matchedServerLine = rawLines
              .where((sl) => (sl as Map)['id']?.toString() == targetLineId)
              .firstOrNull;

          if (matchedServerLine == null) {
            allMatch = false;
            break;
          }

          final sReceived =
              (matchedServerLine as Map)['received_quantity'] as int? ?? 0;
          if (sReceived < targetQty) {
            allMatch = false;
            break;
          }
        }

        if (allMatch) {
          confirmed = true;
        }
      } else if (op.operationType == 'receive_all') {
        if (serverStatus == 'received' || serverStatus == 'completed') {
          final rawLines = details['lines'] as List? ?? [];
          bool allLinesReceived = rawLines.isNotEmpty;
          for (final l in rawLines) {
            final map = Map<String, dynamic>.from(l as Map);
            final expected = (map['quantity'] as num?)?.toInt() ?? 0;
            final rec = (map['received_quantity'] as num?)?.toInt() ?? 0;
            if (rec < expected) {
              allLinesReceived = false;
              break;
            }
          }
          if (allLinesReceived) {
            confirmed = true;
          }
        }
      } else if (op.operationType == 'recovery') {
        final expectedReqId = op.recoveryRequestId ?? op.operationId;
        final expectedLineId = op.lineId ?? op.payload['line_id']?.toString();
        final expectedQty = (op.payload['quantity'] as num?)?.toInt();

        // Missing expected identity or quantity must fail closed, never become a wildcard.
        if (expectedReqId.isEmpty ||
            expectedLineId == null ||
            expectedLineId.isEmpty ||
            expectedQty == null ||
            expectedQty <= 0) {
          confirmed = false;
        } else {
          final recoveries = await _transfersRepo.getTransferRecoveries(
            transferId: targetId,
            requestId: expectedReqId,
            businessId: bizId,
          );

          if (!mounted ||
              CurrentBusinessService.instance.currentBusinessId != bizId ||
              AuthService.instance.currentUser?.id != uid ||
              CurrentBusinessService.instance.locationGeneration != locGen ||
              _contextGeneration != ctxGen ||
              widget.transferId.trim() != targetId) {
            return;
          }

          if (recoveries.isNotEmpty) {
            final matched = recoveries.any((rec) {
              final recReqId = rec['request_id']?.toString();
              final recBizId = rec['business_id']?.toString();
              final recTrfId = rec['transfer_id']?.toString();
              final recLineId = rec['line_id']?.toString();
              final recQty = (rec['quantity'] as num?)?.toInt();

              return recReqId == expectedReqId &&
                  recBizId == bizId &&
                  recTrfId == targetId &&
                  recLineId == expectedLineId &&
                  recQty == expectedQty;
            });
            if (matched) {
              confirmed = true;
            }
          }
        }
      } else if (op.operationType == 'resolve_discrepancy') {
        // Authoritative read discrepancy resolution reconciliation
        final isResolved = details['discrepancy_resolved'] == true;
        final serverNotes = details['discrepancy_resolution_notes']?.toString();
        final serverResolvedBy = details['discrepancy_resolved_by']?.toString();
        final expectedNotes = op.payload['resolutionNotes']?.toString();
        final expectedActor = op.userId;

        // Old, missing, inaccessible, or conflicting evidence must retain uncertainty.
        // Missing discrepancy_resolved_by must strictly retain uncertainty.
        if (isResolved &&
            expectedNotes != null &&
            serverNotes == expectedNotes &&
            expectedActor.isNotEmpty &&
            serverResolvedBy != null &&
            serverResolvedBy.isNotEmpty &&
            serverResolvedBy == expectedActor) {
          confirmed = true;
        }
      }

      if (confirmed) {
        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }

        await PendingTransferOperationStore.instance.markConfirmed(
          op.operationId,
        );

        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }

        setState(() {
          _isReconciling = false;
          _unresolvedOp = null;
          _reconciliationMessage = null;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Operation ${op.operationId.substring(0, 8)}... reconciled successfully as confirmed.',
              ),
              backgroundColor: const Color(0xFF16A34A),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        if (!mounted ||
            CurrentBusinessService.instance.currentBusinessId != bizId ||
            AuthService.instance.currentUser?.id != uid ||
            CurrentBusinessService.instance.locationGeneration != locGen ||
            _contextGeneration != ctxGen ||
            widget.transferId.trim() != targetId) {
          return;
        }
        setState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Authoritative read shows transfer is in $serverStatus status or recovery line/quantity does not match. Uncertainty retained. You may re-check outcome or consult server logs.';
        });
      }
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
    if (_hasForeignLock && _unresolvedOp == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF59E0B)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              color: Color(0xFFB45309),
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Resource Locked by Concurrent Session',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Transfer ${widget.transferId} is currently locked by an unresolved operation from another user session. Mutations are locked until that operation is reconciled.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF78350F),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final op = _unresolvedOp;
    if (op == null) return const SizedBox.shrink();

    final isInterrupted = op.status == 'in_flight';
    final statusLabel =
        isInterrupted ? 'In-Flight / Interrupted' : 'Outcome Uncertain';
    final opShort = op.operationId.length >= 8
        ? op.operationId.substring(0, 8)
        : op.operationId;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFB45309),
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Unresolved Transfer Operation ($statusLabel)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A pending ${op.operationType} operation ($opShort...) was sent but completion could not be confirmed. Mutations are locked. Click "Check Outcome" to reconcile with server state.',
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
              ElevatedButton.icon(
                onPressed: _isReconciling ? null : _reconcileUnresolvedOperation,
                icon: _isReconciling
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 16),
                label: const Text('Check Outcome'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFB45309),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (_reconciliationMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.85),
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

  Widget _buildDiscrepancyResolutionCard() {
    final shortageItems = _items.where((i) => i.shortage > 0).toList();
    final totalShortage = shortageItems.fold<int>(0, (sum, i) => sum + i.shortage);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Receiving Discrepancy (Unresolved Shortage)',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total shortage: $totalShortage unit(s) across ${shortageItems.length} manifest line(s).',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                key: const Key('resolve-discrepancy-button'),
                onPressed: _canResolveDiscrepancy && !_isActionInProgress
                    ? _showResolveDiscrepancyDialog
                    : null,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                label: const Text('Resolve Discrepancy'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE2E8F0),
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
          if (!_canResolveDiscrepancy && _discrepancyDisabledReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _discrepancyDisabledReason,
              key: const Key('discrepancy-disabled-reason'),
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF92400E),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if (shortageItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shortage Breakdown:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...shortageItems.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${item.name} (${item.sku})',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF181513),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Shipped: ${item.sentQty} | Received: ${item.receivedQty ?? 0} | Shortage: -${item.shortage}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFFDC2626),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Inventory Effect: Resolving this discrepancy closes the transfer as "Received" and formalizes missing units as transit loss without duplicate stock deductions. The destination keeps already received stock. Any recovered units must later be processed via Audited Stock Recovery.',
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: const Color(0xFF78350F),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  void _showResolveDiscrepancyDialog() {
    final notesController = TextEditingController();
    String? validationError;

    final openBizId = CurrentBusinessService.instance.currentBusinessId;
    final openUid = AuthService.instance.currentUser?.id;
    final openLocGen = CurrentBusinessService.instance.locationGeneration;
    final openCtxGen = _contextGeneration;
    final openTid = widget.transferId.trim();

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isSubmitting = false;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              title: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFD97706),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Resolve Transfer Discrepancy',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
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
                      'Are you sure you want to resolve the discrepancy for transfer ${widget.transferId}? This action will close the transfer as "Received" and formalize missing units as transit loss.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF64748B),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Audit Resolution Notes (Required)',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('discrepancy-resolution-notes-input'),
                      controller: notesController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'Enter reason and audit reference (e.g. carrier claim #5432)...',
                        hintStyle: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF94A3B8)),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        errorText: validationError,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
                TextButton(
                  key: const Key('resolve-discrepancy-cancel-button'),
                  onPressed: (_isActionInProgress || isSubmitting)
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(color: const Color(0xFF64748B)),
                  ),
                ),
                ElevatedButton(
                  key: const Key('resolve-discrepancy-confirm-button'),
                  onPressed: (_isActionInProgress || isSubmitting)
                      ? null
                      : () async {
                          if (isSubmitting || _isActionInProgress) return;

                          // 1. Recheck context before dispatch
                          final currentBiz = CurrentBusinessService.instance.currentBusinessId;
                          final currentUid = AuthService.instance.currentUser?.id;
                          final currentLocGen = CurrentBusinessService.instance.locationGeneration;
                          if (currentBiz != openBizId ||
                              currentUid != openUid ||
                              currentLocGen != openLocGen ||
                              _contextGeneration != openCtxGen ||
                              widget.transferId.trim() != openTid) {
                            Navigator.of(dialogContext).pop();
                            return;
                          }

                          // 2. Recheck location & permission before dispatch
                          if (!_canResolveDiscrepancy) {
                            setDialogState(() {
                              validationError = 'Permission or location access denied to resolve discrepancy.';
                            });
                            return;
                          }

                          final notes = notesController.text.trim();
                          if (notes.isEmpty) {
                            setDialogState(() {
                              validationError = 'Resolution notes are required to resolve a discrepancy.';
                            });
                            return;
                          }

                          isSubmitting = true;
                          final messenger = ScaffoldMessenger.of(context);
                          final nav = Navigator.of(dialogContext);
                          setState(() => _isActionInProgress = true);
                          setDialogState(() {});

                          try {
                            await _transfersRepo.resolveTransferDiscrepancy(
                              transferId: openTid,
                              resolutionNotes: notes,
                            );

                            nav.pop();

                            // Recheck context and mounted after dispatch before awaiting refresh
                            final isCtxMatchBeforeRefresh = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid;

                            if (!isCtxMatchBeforeRefresh) {
                              return;
                            }

                            await _loadTransferDetails();

                            // Recheck context after refresh and before publishing feedback
                            final isCtxMatchAfterRefresh = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid;

                            if (!isCtxMatchAfterRefresh) {
                              // Committed operation remains confirmed in durable journal; suppress stale UI feedback
                              return;
                            }

                            messenger.hideCurrentSnackBar();
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Transfer discrepancy resolved successfully.'),
                                backgroundColor: Color(0xFF16A34A),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          } catch (e) {
                            nav.pop();
                            final isCtxMatchOnError = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid;

                            if (!isCtxMatchOnError) {
                              return;
                            }

                            final isRejection =
                                PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                            if (isRejection) {
                              messenger.hideCurrentSnackBar();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text('Discrepancy resolution rejected: ${e.toString().replaceAll('Exception: ', '')}'),
                                  backgroundColor: const Color(0xFFDC2626),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } else {
                              final isConfirmationFailure =
                                  e.toString().contains('Authoritative confirmation failed') ||
                                  e.toString().contains('malformed') ||
                                  e.toString().contains('contradictory');
                              final msg = isConfirmationFailure
                                  ? 'Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain. Form input is preserved; blind resubmission is blocked to prevent duplicate orders.'
                                  : 'Discrepancy resolution outcome could not be confirmed. Outcome is uncertain. Operation recorded in recovery journal; blind resubmission blocked.';
                              messenger.hideCurrentSnackBar();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(msg),
                                  backgroundColor: const Color(0xFFD97706),
                                  duration: const Duration(seconds: 6),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _isActionInProgress = false);
                              _checkUnresolvedOperation();
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _isActionInProgress
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Confirm Resolution'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildAuditedStockRecoveryCard() {
    final isPendingOrFailed = _isLoadingDetails || _detailsRecordMissing || _detailsErrorMessage != null;
    final recoverableItems = _items.where((i) => i.shortage > 0).toList();
    final allAccounted = !isPendingOrFailed && recoverableItems.isEmpty;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: allAccounted ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: allAccounted ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: allAccounted ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  allAccounted ? Icons.check_circle_rounded : Icons.inventory_2_outlined,
                  color: allAccounted ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Audited Stock Recovery',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _isLoadingDetails
                          ? 'Verifying authoritative transfer details and location eligibility...'
                          : _detailsRecordMissing
                              ? 'Transfer details missing or inaccessible in current tenant.'
                              : _detailsErrorMessage != null
                                  ? 'Error loading transfer details: $_detailsErrorMessage'
                                  : allAccounted
                                      ? 'All units accounted for. Discrepancy fully closed.'
                                      : 'Discrepancy resolved. Recoverable transit loss: ${recoverableItems.fold<int>(0, (s, i) => s + i.shortage)} unit(s).',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: allAccounted ? const Color(0xFF15803D) : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (!allAccounted)
                ElevatedButton.icon(
                  key: const Key('recover-stock-button'),
                  onPressed: _canRecoverStock && !_isActionInProgress
                      ? _showRecoverStockDialog
                      : null,
                  icon: const Icon(Icons.add_task_rounded, size: 16),
                  label: const Text('Recover Found Stock'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFE2E8F0),
                    disabledForegroundColor: const Color(0xFF94A3B8),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
          if (!allAccounted && !_canRecoverStock && _recoveryDisabledReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _recoveryDisabledReason,
              key: const Key('recovery-disabled-reason'),
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF64748B),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if ((_discrepancyResolutionNotes != null && _discrepancyResolutionNotes!.isNotEmpty) ||
              _discrepancyResolvedBy != null ||
              _discrepancyResolvedAt != null) ...[
            const SizedBox(height: 10),
            Text(
              'Resolution Audit Notes: ${_discrepancyResolutionNotes ?? 'Completed'}'
              '${_discrepancyResolvedBy != null ? ' (by $_discrepancyResolvedBy)' : ''}'
              '${_discrepancyResolvedAt != null ? ' at $_discrepancyResolvedAt' : ''}',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: const Color(0xFF475569),
              ),
            ),
          ],
          if (!allAccounted) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recoverable Lines:',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...recoverableItems.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${item.name} (${item.sku})',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF181513),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Sent: ${item.sentQty} | Received: ${item.receivedQty ?? 0} | Recovered: ${item.recoveredQty} | Remaining: ${item.shortage}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF2563EB),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Inventory Effect: Recovered units credit destination inventory with an immutable "transfer_in" ledger transaction.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showRecoverStockDialog() {
    final recoverableItems = _items.where((i) => i.shortage > 0).toList();
    if (recoverableItems.isEmpty) return;

    final openBizId = CurrentBusinessService.instance.currentBusinessId;
    final openUid = AuthService.instance.currentUser?.id;
    final openLocGen = CurrentBusinessService.instance.locationGeneration;
    final openCtxGen = _contextGeneration;
    final openTid = widget.transferId.trim();

    String selectedLineId = recoverableItems.first.lineId;
    final qtyController = TextEditingController();
    final notesController = TextEditingController();
    String? qtyError;
    String? notesError;
    final Map<String, String> lineRequestIds = {};

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isSubmitting = false;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final currentSelected = recoverableItems.firstWhere(
              (i) => i.lineId == selectedLineId,
              orElse: () => recoverableItems.first,
            );
            final maxPermissible = currentSelected.shortage;

            // Recompute journal lock and preserved request UUID dynamically for selected line!
            final existingUnresolved = PendingTransferOperationStore.instance
                .getAnyUnresolvedForRecovery(
              transferId: openTid,
              lineId: selectedLineId,
              businessId: CurrentBusinessService.instance.currentBusinessId ?? '',
            );
            final isLineUnresolved = existingUnresolved != null &&
                (existingUnresolved.status == 'in_flight' || existingUnresolved.status == 'outcome_uncertain');
            final isAlreadyUncertain = existingUnresolved != null &&
                existingUnresolved.status == 'outcome_uncertain';
            final preservedReqId = existingUnresolved?.recoveryRequestId ??
                lineRequestIds.putIfAbsent(selectedLineId, () => PendingTransferOperationStore.generateOperationId());

            final isTransferLocked = _hasForeignLock ||
                (_unresolvedOp != null && _unresolvedOp!.operationType != 'recovery');
            final isConfirmDisabled = isSubmitting ||
                _isActionInProgress ||
                isLineUnresolved ||
                isTransferLocked;

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              title: Row(
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    color: Color(0xFF2563EB),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Audited Stock Recovery',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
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
                    if (isAlreadyUncertain) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFF59E0B)),
                        ),
                        child: Text(
                          'An unresolved recovery operation already exists for this line with Request ID $preservedReqId. Blind resubmission is blocked; please use Check Outcome to reconcile.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF92400E),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    Text(
                      'Select Transfer Line',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      key: const Key('recovery-line-select'),
                      value: selectedLineId,
                      isExpanded: true,
                      items: recoverableItems.map((item) {
                        return DropdownMenuItem<String>(
                          value: item.lineId,
                          child: Text(
                            '${item.name} (${item.sku}) — Short: ${item.shortage}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null && val != selectedLineId) {
                          setDialogState(() {
                            selectedLineId = val;
                            qtyError = null;
                            notesError = null;
                            // Pre-fill or preserve recorded payload if line has an existing operation
                            final lineOp = PendingTransferOperationStore.instance
                                .getAnyUnresolvedForRecovery(
                              transferId: openTid,
                              lineId: val,
                              businessId: CurrentBusinessService.instance.currentBusinessId ?? '',
                            );
                            if (lineOp != null && lineOp.payload.isNotEmpty) {
                              if (lineOp.payload['quantity'] != null) {
                                qtyController.text = lineOp.payload['quantity'].toString();
                              }
                              if (lineOp.payload['recoveryNotes'] != null) {
                                notesController.text = lineOp.payload['recoveryNotes'].toString();
                              }
                            }
                          });
                        }
                      },
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Recovery Quantity (Max: $maxPermissible whole units)',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('recovery-quantity-input'),
                      controller: qtyController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: 'Enter whole units to recover...',
                        hintStyle: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF94A3B8)),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        errorText: qtyError,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Recovery Audit Notes (Required)',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('recovery-notes-input'),
                      controller: notesController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Enter audit notes explaining how stock was found...',
                        hintStyle: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF94A3B8)),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                        errorText: notesError,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Request UUID: $preservedReqId',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
                TextButton(
                  key: const Key('recovery-cancel-button'),
                  onPressed: (_isActionInProgress || isSubmitting)
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(color: const Color(0xFF64748B)),
                  ),
                ),
                ElevatedButton(
                  key: const Key('recovery-confirm-button'),
                  onPressed: isConfirmDisabled
                      ? null
                      : () async {
                          if (isSubmitting || _isActionInProgress || isLineUnresolved || isTransferLocked) return;

                          // 1. Recheck context before dispatch
                          final currentBiz = CurrentBusinessService.instance.currentBusinessId;
                          final currentUid = AuthService.instance.currentUser?.id;
                          final currentLocGen = CurrentBusinessService.instance.locationGeneration;
                          if (currentBiz != openBizId ||
                              currentUid != openUid ||
                              currentLocGen != openLocGen ||
                              _contextGeneration != openCtxGen ||
                              widget.transferId.trim() != openTid) {
                            Navigator.of(dialogContext).pop();
                            return;
                          }

                          // 2. Recheck destination location access before dispatch
                          if (!_canRecoverStock) {
                            setDialogState(() {
                              notesError = 'Destination location access required to recover stock.';
                            });
                            return;
                          }

                          final rawQtyStr = qtyController.text.trim();
                          final parsedQty = int.tryParse(rawQtyStr);
                          final notes = notesController.text.trim();

                          bool hasError = false;
                          if (parsedQty == null || parsedQty <= 0 || parsedQty > maxPermissible) {
                            setDialogState(() {
                              qtyError = 'Quantity must be a positive whole number between 1 and $maxPermissible.';
                            });
                            hasError = true;
                          } else {
                            setDialogState(() => qtyError = null);
                          }

                          if (notes.isEmpty) {
                            setDialogState(() {
                              notesError = 'Recovery notes are mandatory for audited recovery.';
                            });
                            hasError = true;
                          } else {
                            setDialogState(() => notesError = null);
                          }

                          if (hasError) return;

                          isSubmitting = true;
                          final messenger = ScaffoldMessenger.of(context);
                          final nav = Navigator.of(dialogContext);
                          setState(() => _isActionInProgress = true);
                          setDialogState(() {});

                          try {
                            final result = await _transfersRepo.recoverResolvedTransferStock(
                              transferId: openTid,
                              lineId: selectedLineId,
                              quantity: parsedQty!,
                              recoveryNotes: notes,
                              requestId: preservedReqId,
                            );

                            nav.pop();

                            // Recheck context and mounted after dispatch before awaiting refresh
                            final isCtxMatchBeforeRefresh = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid;

                            if (!isCtxMatchBeforeRefresh) {
                              return;
                            }

                            await _loadTransferDetails();

                            // Recheck context and request identity after refresh and before publishing feedback
                            final isCtxMatchAfterRefresh = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid &&
                                (result['request_id'] == null || result['request_id'] == preservedReqId);

                            if (!isCtxMatchAfterRefresh) {
                              // Committed operation remains confirmed in durable journal; suppress stale UI feedback
                              return;
                            }

                            final isReplay = result['idempotent_replay'] == true;
                            final credited = isReplay ? 0 : (result['recovered_quantity'] as num?)?.toInt() ?? parsedQty;
                            final msg = isReplay
                                ? 'Audited recovery already processed with identical request ID (0 new units credited).'
                                : 'Recovered $credited unit(s) credited to destination inventory.';
                            messenger.hideCurrentSnackBar();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(msg),
                                backgroundColor: const Color(0xFF16A34A),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          } catch (e) {
                            nav.pop();
                            final isCtxMatchOnError = mounted &&
                                CurrentBusinessService.instance.currentBusinessId == openBizId &&
                                AuthService.instance.currentUser?.id == openUid &&
                                CurrentBusinessService.instance.locationGeneration == openLocGen &&
                                _contextGeneration == openCtxGen &&
                                widget.transferId.trim() == openTid;

                            if (!isCtxMatchOnError) {
                              return;
                            }

                            final isRejection =
                                PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                            if (isRejection) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text('Recovery rejected: ${e.toString().replaceAll('Exception: ', '')}'),
                                  backgroundColor: const Color(0xFFDC2626),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } else {
                              final isConfirmationFailure =
                                  e.toString().contains('Authoritative confirmation failed') ||
                                  e.toString().contains('malformed') ||
                                  e.toString().contains('contradictory');
                              final msg = isConfirmationFailure
                                  ? 'Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain. Operation recorded in recovery journal with Request ID $preservedReqId.'
                                  : 'Recovery outcome could not be confirmed. Outcome is uncertain. Operation recorded with Request ID $preservedReqId; blind resubmission blocked.';
                              messenger.hideCurrentSnackBar();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(msg),
                                  backgroundColor: const Color(0xFFD97706),
                                  duration: const Duration(seconds: 6),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _isActionInProgress = false);
                              _checkUnresolvedOperation();
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _isActionInProgress
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Confirm Recovery'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _sourceLocationId = widget.sourceLocationId;
    _destinationLocationId = widget.destinationLocationId;
    _currentStatus = widget.status;
    _hasDiscrepancy = widget.hasDiscrepancy ?? false;
    _discrepancyResolved = widget.discrepancyResolved ?? false;
    _discrepancyResolvedAt = widget.discrepancyResolvedAt;
    _discrepancyResolvedBy = widget.discrepancyResolvedBy;
    _discrepancyResolutionNotes = widget.discrepancyResolutionNotes;
    _items = widget.initialItems != null
        ? List<TransferOrderItemData>.from(widget.initialItems!)
        : [];
    CurrentBusinessService.instance.addListener(_handleBusinessServiceChange);
    _checkUnresolvedOperation();
    _loadTransferDetails();
  }

  @override
  void didUpdateWidget(TransferOrderDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sourceLocationId = widget.sourceLocationId;
    _destinationLocationId = widget.destinationLocationId;
    if (oldWidget.transferId != widget.transferId) {
      _contextGeneration++;
      _checkUnresolvedOperation();
      _currentStatus = widget.status;
      _hasDiscrepancy = widget.hasDiscrepancy ?? false;
      _discrepancyResolved = widget.discrepancyResolved ?? false;
      _discrepancyResolvedAt = widget.discrepancyResolvedAt;
      _discrepancyResolvedBy = widget.discrepancyResolvedBy;
      _discrepancyResolutionNotes = widget.discrepancyResolutionNotes;
      if (widget.initialItems != null && widget.initialItems!.isNotEmpty) {
        setState(() {
          _items = List<TransferOrderItemData>.from(widget.initialItems!);
        });
      }
      _loadTransferDetails();
    } else {
      if (oldWidget.status != widget.status ||
          oldWidget.hasDiscrepancy != widget.hasDiscrepancy ||
          oldWidget.discrepancyResolved != widget.discrepancyResolved ||
          (_items.isEmpty && widget.initialItems != null && widget.initialItems!.isNotEmpty) ||
          (oldWidget.initialItems != widget.initialItems && widget.initialItems != null)) {
        setState(() {
          _currentStatus = widget.status;
          _hasDiscrepancy = widget.hasDiscrepancy ?? false;
          _discrepancyResolved = widget.discrepancyResolved ?? false;
          _discrepancyResolvedAt = widget.discrepancyResolvedAt;
          _discrepancyResolvedBy = widget.discrepancyResolvedBy;
          _discrepancyResolutionNotes = widget.discrepancyResolutionNotes;
          if (widget.initialItems != null && widget.initialItems!.isNotEmpty) {
            _items = List<TransferOrderItemData>.from(widget.initialItems!);
          }
        });
      }
    }
  }

  Future<void> _loadTransferDetails() async {
    final tid = widget.transferId.trim();
    if (tid.isEmpty || !TransfersRepository.canonicalUuidRegex.hasMatch(tid)) {
      return;
    }
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    if (bizId.isEmpty) {
      if (mounted) {
        setState(() {
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
          _isLoadingDetails = false;
          _detailsRecordMissing = true;
          _detailsErrorMessage = null;
        });
      }
      return;
    }

    final uid = AuthService.instance.currentUser?.id ?? '';
    final locGen = CurrentBusinessService.instance.locationGeneration;
    final startCtxGen = _contextGeneration;
    final reqSeq = ++_loadDetailsRequestId;

    setState(() {
      _isLoadingDetails = true;
      _detailsErrorMessage = null;
      _detailsRecordMissing = false;
    });

    try {
      final details = await _transfersRepo.getTransferDetails(
        transferId: tid,
        businessId: bizId,
      );

      // Verify tenant, actor, location/context generation and request identity before publishing results
      if (!mounted ||
          widget.transferId.trim() != tid ||
          CurrentBusinessService.instance.currentBusinessId != bizId ||
          AuthService.instance.currentUser?.id != uid ||
          CurrentBusinessService.instance.locationGeneration != locGen ||
          _contextGeneration != startCtxGen ||
          reqSeq != _loadDetailsRequestId) {
        return;
      }

      if (details != null) {
        final retBiz = details['business_id']?.toString();
        if (retBiz != null && retBiz.isNotEmpty && retBiz != bizId) {
          // Cross-tenant record rejected
          if (mounted) {
            setState(() {
              _items = [];
              _rawLines = [];
              _sourceLocationId = null;
              _destinationLocationId = null;
              _isLoadingDetails = false;
              _detailsRecordMissing = true;
              _detailsErrorMessage = null;
            });
          }
          return;
        }
        final rawLines = details['lines'] as List? ?? [];
        setState(() {
          _isLoadingDetails = false;
          _detailsRecordMissing = false;
          _detailsErrorMessage = null;
          _sourceLocationId = details['source_location_id']?.toString() ?? widget.sourceLocationId;
          _destinationLocationId = details['destination_location_id']?.toString() ?? widget.destinationLocationId;
          _currentStatus = details['status']?.toString() ?? widget.status;
          _hasDiscrepancy = details['has_discrepancy'] == true;
          _discrepancyResolved = details['discrepancy_resolved'] == true;
          _discrepancyResolvedAt = details['discrepancy_resolved_at']?.toString();
          _discrepancyResolvedBy = details['discrepancy_resolved_by']?.toString();
          _discrepancyResolutionNotes = details['discrepancy_resolution_notes']?.toString();
          _rawLines = rawLines.map((l) => Map<String, dynamic>.from(l as Map)).toList();
          if (_rawLines.isNotEmpty) {
            _items = _rawLines.map((line) {
              final sent = (line['quantity'] as num?)?.toInt() ?? 0;
              final rec = (line['received_quantity'] as num?)?.toInt() ?? 0;
              final recov = (line['recovered_quantity'] as num?)?.toInt() ?? 0;
              return TransferOrderItemData(
                lineId: line['id']?.toString() ?? '',
                name: line['product_name']?.toString() ?? 'Item',
                sku: line['sku']?.toString() ?? '',
                variant: line['variant_id']?.toString() ?? '',
                requestedQty: sent,
                sentQty: sent,
                receivedQty: rec,
                recoveredQty: recov,
                status: (rec + recov) >= sent ? 'Received' : (rec > 0 ? 'Partially Received' : 'In Transit'),
                imageAsset: 'assets/images/sample_product.png',
              );
            }).toList();
          } else {
            _items = [];
          }
        });
      } else {
        // Missing or inaccessible record: invalidate old action data
        setState(() {
          _isLoadingDetails = false;
          _detailsRecordMissing = true;
          _detailsErrorMessage = null;
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
        });
      }
    } catch (e) {
      debugPrint('[TransferOrderDetailView] _loadTransferDetails error: $e');
      if (mounted &&
          CurrentBusinessService.instance.currentBusinessId == bizId &&
          AuthService.instance.currentUser?.id == uid &&
          CurrentBusinessService.instance.locationGeneration == locGen &&
          _contextGeneration == startCtxGen &&
          reqSeq == _loadDetailsRequestId) {
        setState(() {
          _isLoadingDetails = false;
          _detailsErrorMessage = e.toString().replaceAll('Exception: ', '');
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
        });
      }
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_handleBusinessServiceChange);
    super.dispose();
  }

  void _handleBusinessServiceChange() {
    if (mounted) {
      setState(() {
        _contextGeneration++;
        _items = [];
        _rawLines = [];
        _sourceLocationId = null;
        _destinationLocationId = null;
        _isActionInProgress = false;
        _isLoadingDetails = false;
        _detailsRecordMissing = true;
        _detailsErrorMessage = null;
        _checkUnresolvedOperation();
      });
      _loadTransferDetails();
    }
  }

  void _toggleSelectAll(bool? val) {
    setState(() {
      _selectAll = val ?? false;
      for (final item in _items) {
        item.isSelected = _selectAll;
      }
    });
  }

  void _showTrackShipmentModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.local_shipping_outlined,
              color: Color(0xFF2563EB),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Track Shipment',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tracking ID: ${widget.trackingId}',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Carrier: ${widget.carrier} • Status: ${widget.status}',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.circle,
                        size: 10,
                        color: Color(0xFF16A34A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Jan 16, 02:30 PM: Dispatched from Main Warehouse',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.circle,
                        size: 10,
                        color: Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Jan 17, 11:00 AM: In Transit to destination hub',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showReceiveConfirmationDialog() {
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

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate receipt: Active business and authenticated user session required.'),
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
          'Receive Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'Are you sure you want to mark this transfer as received at ${widget.destName}? This will update destination inventory levels.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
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
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              setState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive_all',
                  payload: {'receive_all': true},
                  baseline: {'status': widget.status},
                );
              } catch (e) {
                if (mounted) {
                  setState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot dispatch receipt: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  setState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Receipt dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.receiveTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Transfer ${widget.transferId} marked as received.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error receiving transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Receipt outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Confirm Receipt'),
          ),
        ],
      ),
    );
  }

  void _showCancelConfirmationDialog() {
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

    final normStatus = widget.status.trim().toLowerCase();
    final isInTransit = normStatus == 'in_transit' || normStatus == 'in transit';

    if (isInTransit) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text(
            'Cancellation Blocked',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFFDC2626),
            ),
          ),
          content: Text(
            'Cannot cancel an in-transit transfer without a verified physical return workflow. Goods currently in transit cannot be automatically restored to source inventory.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF64748B),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
              ),
              child: const Text('Understood'),
            ),
          ],
        ),
      );
      return;
    }

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate cancellation: Active business and authenticated user session required.'),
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
          'Cancel Draft Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFDC2626),
          ),
        ),
        content: Text(
          'Are you sure you want to cancel this draft transfer order? No inventory has been dispatched.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Keep Active',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              setState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'cancel',
                  baseline: {
                    'status': 'draft',
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  setState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot cancel transfer: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  setState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Cancellation dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.cancelTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Draft transfer ${widget.transferId} was cancelled.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCancelTransfer?.call();
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error cancelling transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Cancellation outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Cancel Transfer'),
          ),
        ],
      ),
    );
  }

  void _showShipConfirmationDialog() {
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

    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocationGen = CurrentBusinessService.instance.locationGeneration;
    final capturedTransferId = widget.transferId;
    final capturedContextGen = _contextGeneration;
    final capturedUserId = AuthService.instance.currentUser?.id;

    if (capturedBizId == null || capturedBizId.isEmpty || capturedUserId == null || capturedUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate shipment: Active business and authenticated user session required.'),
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
          'Ship Transfer ${widget.transferId}',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        content: Text(
          'Are you sure you want to mark this transfer as shipped from ${widget.sourceName}? This will deduct inventory from source available stock.',
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF64748B),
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
              if (_isActionInProgress) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  AuthorizationService.instance.can('transfers.manage') &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
                      ),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Synchronously acquire busy lock BEFORE first await
              setState(() => _isActionInProgress = true);

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'ship',
                  baseline: {'status': 'draft'},
                );
              } catch (e) {
                if (mounted) {
                  setState(() => _isActionInProgress = false);
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Cannot dispatch shipment: Failed to persist durable operation safely ($e).'),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              // Recheck context, actor, and permissions AFTER journal persistence and BEFORE RPC dispatch
              final postBiz = CurrentBusinessService.instance.currentBusinessId;
              final postLocGen = CurrentBusinessService.instance.locationGeneration;
              final postUid = AuthService.instance.currentUser?.id;
              final postPerm = AuthorizationService.instance.can('transfers.manage');

              if (!mounted ||
                  postBiz != capturedBizId ||
                  postLocGen != capturedLocationGen ||
                  postUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  setState(() {
                    _isActionInProgress = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Shipment dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _transfersRepo.shipTransfer(widget.transferId);
                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Transfer ${widget.transferId} marked as shipped.',
                    ),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onReceiveTransfer?.call();
              } catch (e) {
                final isRejection = PendingTransferOperationStore.isRecognizedDatabaseRejection(e);
                if (isRejection) {
                  await PendingTransferOperationStore.instance.markDefinitelyRejected(
                    opId,
                    errorDetails: e.toString(),
                  );
                } else {
                  await PendingTransferOperationStore.instance.markOutcomeUncertain(
                    opId,
                    errorDetails: e.toString(),
                  );
                }
                _checkUnresolvedOperation();

                if (mounted &&
                    CurrentBusinessService.instance.currentBusinessId == capturedBizId &&
                    AuthService.instance.currentUser?.id == capturedUserId &&
                    _contextGeneration == capturedContextGen) {
                  final errNotice = isRejection
                      ? 'Error shipping transfer: ${e.toString().replaceAll('Exception: ', '')}'
                      : 'Shipment outcome uncertain due to network/communication issue. The server may have processed the request. Click "Check Outcome" to reconcile safely.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errNotice),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => _isActionInProgress = false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Confirm Shipment'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 1080;

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_unresolvedOp != null || _hasForeignLock) _buildUnresolvedBanner(),
              isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left Column (~68% width)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHeader(),
                              const SizedBox(height: 18),
                              _buildSourceDestinationCard(),
                              const SizedBox(height: 14),
                              _buildMilestonesRow(),
                              const SizedBox(height: 24),
                              if (_hasDiscrepancy && !_discrepancyResolved && (_currentStatus.toLowerCase() == 'in_transit' || _currentStatus.toLowerCase() == 'in transit')) ...[
                                _buildDiscrepancyResolutionCard(),
                                const SizedBox(height: 18),
                              ] else if (_discrepancyResolved) ...[
                                _buildAuditedStockRecoveryCard(),
                                const SizedBox(height: 18),
                              ],
                              _buildTabsAndAddItemsBar(),
                              const SizedBox(height: 14),
                              _buildItemsTable(),
                              const SizedBox(height: 32),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),

                        // Right Column (~32% width)
                        SizedBox(
                          width: 350,
                          child: Column(
                            children: [
                              _buildTransferDetailsCard(),
                              const SizedBox(height: 16),
                              _buildShipmentInformationCard(),
                              const SizedBox(height: 16),
                              _buildActionButtons(),
                              const SizedBox(height: 16),
                              _buildNoteCard(),
                              const SizedBox(height: 32),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHeader(),
                        const SizedBox(height: 18),
                        _buildSourceDestinationCard(),
                        const SizedBox(height: 14),
                        _buildMilestonesRow(),
                        const SizedBox(height: 24),
                        if (_hasDiscrepancy && !_discrepancyResolved && (_currentStatus.toLowerCase() == 'in_transit' || _currentStatus.toLowerCase() == 'in transit')) ...[
                          _buildDiscrepancyResolutionCard(),
                          const SizedBox(height: 18),
                        ] else if (_discrepancyResolved) ...[
                          _buildAuditedStockRecoveryCard(),
                          const SizedBox(height: 18),
                        ],
                        _buildTabsAndAddItemsBar(),
                        const SizedBox(height: 14),
                        _buildItemsTable(),
                        const SizedBox(height: 24),
                        _buildTransferDetailsCard(),
                        const SizedBox(height: 16),
                        _buildShipmentInformationCard(),
                        const SizedBox(height: 16),
                        _buildActionButtons(),
                        const SizedBox(height: 16),
                        _buildNoteCard(),
                        const SizedBox(height: 32),
                      ],
                    ),
            ],
          ),
        );
      },
    );
  }

  // 1. Header: Transfer Order, TR-1042 In Transit, and Track Shipment button
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Transfer Order',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      widget.transferId,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: GoogleFonts.inter(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDBEAFE)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF2563EB),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.status,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Movement of inventory between warehouse locations.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        InkWell(
          onTap: widget.onTrackShipment ?? _showTrackShipmentModal,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.local_shipping_outlined,
                  size: 16,
                  color: Color(0xFF181513),
                ),
                const SizedBox(width: 7),
                Text(
                  'Track Shipment',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // 2. Source -> Destination Card
  Widget _buildSourceDestinationCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Source
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.warehouse_outlined,
                    size: 20,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SOURCE',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.sourceName,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.sourceDetails,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Center Arrow
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 22,
              color: const Color(0xFF64748B).withOpacity(0.8),
            ),
          ),

          // Destination
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.storefront_outlined,
                    size: 20,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DESTINATION',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.destName,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.destDetails,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF64748B),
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
    );
  }

  // 3. 3 Status Timeline / Milestone Cards (APPROVED, DISPATCHED, EXPECTED ARRIVAL)
  Widget _buildMilestonesRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 640;

        if (isNarrow) {
          return Column(
            children: [
              _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'APPROVED',
                title: widget.approvalTime,
                subtitle: widget.approvedBy,
              ),
              const SizedBox(height: 10),
              _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'DISPATCHED',
                title: widget.dispatchTime,
                subtitle: widget.dispatchedVia,
              ),
              const SizedBox(height: 10),
              _buildMilestoneCard(
                icon: Icons.local_shipping_outlined,
                iconColor: const Color(0xFF2563EB),
                iconBg: const Color(0xFFEFF6FF),
                label: 'EXPECTED ARRIVAL',
                title: widget.eta,
                subtitle: widget.etaStatus,
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'APPROVED',
                title: widget.approvalTime,
                subtitle: widget.approvedBy,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'DISPATCHED',
                title: widget.dispatchTime,
                subtitle: widget.dispatchedVia,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.local_shipping_outlined,
                iconColor: const Color(0xFF2563EB),
                iconBg: const Color(0xFFEFF6FF),
                label: 'EXPECTED ARRIVAL',
                title: widget.eta,
                subtitle: widget.etaStatus,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMilestoneCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String label,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: iconColor),
          ),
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
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 4. Tabs & Manifest Bar
  Widget _buildTabsAndAddItemsBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            _buildUnderlineTab('Items (${_items.length})', 0),
            const SizedBox(width: 24),
            _buildUnderlineTab('Shipment', 1),
            const SizedBox(width: 24),
            _buildUnderlineTab('Activity Log', 2),
          ],
        ),
      ],
    );
  }

  Widget _buildUnderlineTab(String label, int index) {
    final isActive = _activeTabIndex == index;

    return InkWell(
      onTap: () => setState(() => _activeTabIndex = index),
      child: Container(
        padding: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? const Color(0xFFD97706) : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
            color: isActive ? const Color(0xFF181513) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  // 5. Items Table
  Widget _buildItemsTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Table Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: Checkbox(
                    value: _selectAll,
                    onChanged: _toggleSelectAll,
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
                Expanded(
                  flex: 4,
                  child: Text(
                    'Product',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Variant / SKU',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Requested',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Sent',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Received',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Recovered',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Short',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Status',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Rows
          if (_items.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40),
              alignment: Alignment.center,
              child: Column(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 36,
                    color: Color(0xFFCBD5E1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isLoadingDetails
                        ? 'Loading transfer order details...'
                        : (_detailsErrorMessage != null
                            ? 'Failed to load authoritative transfer details'
                            : (_detailsRecordMissing
                                ? 'Transfer record not found or inaccessible in current business context.'
                                : 'No items on this transfer order')),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _detailsErrorMessage != null
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isLoadingDetails
                        ? 'Fetching latest verified line items from database...'
                        : (_detailsErrorMessage != null
                            ? '$_detailsErrorMessage. Actions disabled to prevent unauthorized operations.'
                            : (_detailsRecordMissing
                                ? 'The requested transfer was not found or belongs to a different business context.'
                                : 'Items scheduled for relocation between locations will appear here.')),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            )
          else
            ...List.generate(_items.length, (index) {
              final item = _items[index];
              final isLast = index == _items.length - 1;

              return ThreadStockHoverRow(
                isSelected: item.isSelected,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                border: isLast
                    ? null
                    : const Border(
                        bottom: BorderSide(color: Color(0xFFF1F5F9)),
                      ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: Checkbox(
                        value: item.isSelected,
                        onChanged: (val) {
                          setState(() {
                            item.isSelected = val ?? false;
                            _selectAll = _items.every((i) => i.isSelected);
                          });
                        },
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

                    // Product thumbnail + Name + SKU
                    Expanded(
                      flex: 5,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              width: 42,
                              height: 42,
                              color: const Color(0xFFF1F5F9),
                              child: Image.asset(
                                item.imageAsset,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    const Icon(
                                      Icons.image_not_supported_outlined,
                                      size: 20,
                                      color: Color(0xFF94A3B8),
                                    ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.sku,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Variant / SKU
                    Expanded(
                      flex: 3,
                      child: Text(
                        item.variant,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                    ),

                    // Requested
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.requestedQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),

                    // Sent
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.sentQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),

                    // Received
                    Expanded(
                      flex: 2,
                      child: Text(
                        item.receivedQty != null ? '${item.receivedQty}' : '—',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),

                    // Recovered
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.recoveredQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: item.recoveredQty > 0
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),

                    // Remaining Shortage
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.shortage}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: item.shortage > 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ),

                    // Status
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.status,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // 6. Right Column: Transfer Details Card
  Widget _buildTransferDetailsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Transfer Details',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: widget.transferId));
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Transfer ID ${widget.transferId} copied to clipboard.',
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(4),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildDetailRow('Transfer ID', widget.transferId, isBold: true),
          const SizedBox(height: 10),
          _buildStatusRow('Status', widget.status),
          const SizedBox(height: 10),
          _buildDetailRow('Total Units', widget.totalUnits, isBold: true),
          const SizedBox(height: 10),
          _buildDetailRow('Variants', widget.variantCount),
          const SizedBox(height: 10),
          _buildDetailRow('Total Value', widget.totalValue, isBold: true),
          const SizedBox(height: 10),
          _buildDetailRow('Created By', widget.createdBy),
          const SizedBox(height: 10),
          _buildDetailRow('Created On', widget.createdOn),
          const SizedBox(height: 10),
          _buildDetailRow('Reference', widget.reference),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: const Color(0xFF181513),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusRow(String label, String status) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF64748B),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF2563EB),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              status,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF2563EB),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 7. Right Column: Shipment Information Card
  Widget _buildShipmentInformationCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Shipment Information',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 14),
          _buildDetailRow('Carrier', widget.carrier),
          const SizedBox(height: 10),
          _buildDetailRow('Tracking ID', widget.trackingId),
          const SizedBox(height: 10),
          _buildDetailRow('Dispatched On', widget.dispatchTime),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: widget.onTrackShipment ?? _showTrackShipmentModal,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Track Shipment',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      Icons.open_in_new_rounded,
                      size: 13,
                      color: Color(0xFF64748B),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 8. Right Column: Action Buttons (Dispatch Transfer, Receive Transfer, Print Transfer Docket, Cancel Transfer)
  Widget _buildActionButtons() {
    final normStatus = _currentStatus.trim().toLowerCase();
    final isDraft = normStatus == 'draft';
    final isInTransit = normStatus == 'in_transit' || normStatus == 'in transit';
    final canManage =
        AuthorizationService.instance.can('transfers.manage') &&
        _unresolvedOp == null &&
        !_hasForeignLock;

    return Column(
      children: [
        if (isDraft) ...[
          // Primary: Dispatch Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const ValueKey('detail_dispatch_transfer_btn'),
              onPressed: canManage ? (widget.onDispatchTransfer ?? _showShipConfirmationDialog) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.send_rounded,
                    size: 16,
                    color: canManage ? Colors.white : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Dispatch Transfer',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: canManage ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (isInTransit) ...[
          // Primary: Receive Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              onPressed: canManage
                  ? (widget.onReceiveTransfer ?? _showReceiveConfirmationDialog)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: canManage ? Colors.white : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Receive Transfer',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: canManage ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (_hasDiscrepancy && !_discrepancyResolved && isInTransit) ...[
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const Key('sidebar-resolve-discrepancy-button'),
              onPressed: _canResolveDiscrepancy && !_isActionInProgress
                  ? _showResolveDiscrepancyDialog
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    'Resolve Discrepancy',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (_discrepancyResolved && _items.any((i) => i.shortage > 0)) ...[
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const Key('sidebar-recover-stock-button'),
              onPressed: _canRecoverStock && !_isActionInProgress
                  ? _showRecoverStockDialog
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_task_rounded, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    'Recover Stock',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Secondary: Print Transfer Docket
        SizedBox(
          width: double.infinity,
          height: 42,
          child: OutlinedButton(
            onPressed:
                widget.onPrintDocket ??
                () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Generating printable transfer docket...'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF181513),
              side: const BorderSide(color: Color(0xFFE2E8F0)),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.article_outlined,
                  size: 16,
                  color: Color(0xFF181513),
                ),
                const SizedBox(width: 8),
                Text(
                  'Print Transfer Docket',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isDraft) ...[
          const SizedBox(height: 10),

          // Safe: Cancel Draft Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton(
              onPressed: canManage ? _showCancelConfirmationDialog : null,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFFDC2626),
                disabledForegroundColor: const Color(0xFF94A3B8),
                side: BorderSide(
                  color: canManage
                      ? const Color(0xFFFECACA)
                      : const Color(0xFFE2E8F0),
                ),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: canManage
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Cancel Draft',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: canManage
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (isInTransit) ...[
          const SizedBox(height: 10),

          // Blocked: In-transit requires physical return workflow
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton(
              onPressed: _showCancelConfirmationDialog,
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xFFF9FAFB),
                foregroundColor: const Color(0xFF9CA3AF),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.block_rounded,
                    size: 16,
                    color: Color(0xFF9CA3AF),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'In-Transit (Cancellation Locked)',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (!canManage) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE8DFD3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: Color(0xFF9E7036),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Transfer management permissions required to modify transfer orders.',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF7E766B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // 9. Right Column: Note Card
  Widget _buildNoteCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 18,
              color: Color(0xFFB45309),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Note',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'You can receive items once they arrive at the destination location.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
