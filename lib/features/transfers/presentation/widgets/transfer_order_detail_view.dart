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
import 'package:threadstock/core/logging/app_logger.dart';

part 'transfer_detail_parts/transfer_detail_models.dart';
part 'transfer_detail_parts/transfer_detail_discrepancy_recovery.dart';
part 'transfer_detail_parts/transfer_detail_action_dialogs.dart';
part 'transfer_detail_parts/transfer_detail_cards_and_items.dart';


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
  void _updateState(VoidCallback fn) => setState(fn);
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


  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_handleBusinessServiceChange);
    super.dispose();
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


}
