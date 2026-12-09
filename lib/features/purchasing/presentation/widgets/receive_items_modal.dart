import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../data/pending_purchase_order_receipt_store.dart';
import '../../data/purchasing_repository.dart';

enum _ReceiveStep { adjustQuantities, reviewConfirm }

/// Dynamic desktop and responsive modal for receiving items against a Purchase Order.
///
/// Implements:
/// - Manual quantity control ([-] [qty] [+]) with integer-only parsing
/// - Inline over-receipt validation
/// - "Receive All Remaining" and "Clear" actions
/// - Barcode and SKU scanner input with autofocus
/// - Exact PO line match, non-PO rejection, and fully-received alerts
/// - Deliberate two-step Review -> Confirm mutation boundary
/// - Single persistent idempotency key per logical confirmation session
/// - Graceful handling of idempotent replay, concurrency conflicts, and typed errors
class ReceiveItemsModal extends StatefulWidget {
  const ReceiveItemsModal({
    super.key,
    required this.po,
    this.onReceiptSuccess,
    this.repository,
  });

  final PurchaseOrderDetail po;
  final VoidCallback? onReceiptSuccess;
  final PurchasingRepository? repository;

  @override
  State<ReceiveItemsModal> createState() => _ReceiveItemsModalState();
}

class _ReceiveItemsModalState extends State<ReceiveItemsModal> {
  _ReceiveStep _step = _ReceiveStep.adjustQuantities;

  // Keyed by line.id -> quantity to receive now
  final Map<String, int> _receiveQuantities = {};
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String> _inlineErrors = {};

  // Barcode scanning state
  bool _isBarcodeMode = false;
  final TextEditingController _barcodeController = TextEditingController();
  final FocusNode _barcodeFocusNode = FocusNode();
  String? _scanFeedback;
  bool _isScanError = false;
  String? _highlightedLineId;

  // Review & Confirmation state
  String? _idempotencyKey;
  bool _isSubmitting = false;
  String? _serverErrorMessage;

  // Collapsible view for completed lines
  bool _showAlreadyReceived = false;

  PurchasingRepository get _repo =>
      widget.repository ?? PurchasingRepository.instance;

  List<PurchaseOrderLineDetail> get _receivableLines =>
      widget.po.lines.where((l) => l.remainingQuantity > 0).toList();

  List<PurchaseOrderLineDetail> get _completedLines =>
      widget.po.lines.where((l) => l.remainingQuantity <= 0).toList();

  int get _selectedLineCount =>
      _receiveQuantities.values.where((q) => q > 0).length;

  int get _selectedUnitCount =>
      _receiveQuantities.values.fold(0, (sum, q) => sum + (q > 0 ? q : 0));

  int get _selectedEstimatedValueCents {
    var total = 0;
    for (final line in _receivableLines) {
      final qty = _receiveQuantities[line.id] ?? 0;
      if (qty > 0) {
        total += qty * line.unitCostCents;
      }
    }
    return total;
  }

  @override
  void initState() {
    super.initState();
    for (final line in _receivableLines) {
      _receiveQuantities[line.id] = 0;
      _controllers[line.id] = TextEditingController(text: '0');
    }

    final bizId = widget.po.businessId.isNotEmpty
        ? widget.po.businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');
    final unresolved = PendingPurchaseOrderReceiptStore.instance
        .getUnresolvedForPo(
          purchaseOrderId: widget.po.id,
          businessId: bizId,
        );
    if (unresolved != null) {
      _idempotencyKey = unresolved.operationId;
      for (final item in unresolved.items) {
        final lineId = item['lineId']?.toString();
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        if (lineId != null && _receiveQuantities.containsKey(lineId)) {
          _receiveQuantities[lineId] = qty;
          _controllers[lineId]?.text = qty.toString();
        }
      }
      _serverErrorMessage =
          'An unresolved receipt transaction (${unresolved.operationId.substring(0, 8)}...) was interrupted. Re-submitting will safely reconcile using the existing transaction identity.';
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _barcodeController.dispose();
    _barcodeFocusNode.dispose();
    super.dispose();
  }

  void _updateLineQuantity(String lineId, int newQty, int remaining) {
    setState(() {
      if (newQty < 0) {
        newQty = 0;
      }
      if (newQty > remaining) {
        _inlineErrors[lineId] = 'Only $remaining units remain to be received.';
      } else {
        _inlineErrors.remove(lineId);
      }
      _receiveQuantities[lineId] = newQty;
      final controller = _controllers[lineId];
      if (controller != null && controller.text != newQty.toString()) {
        controller.text = newQty.toString();
      }
    });
  }

  void _receiveAllRemaining() {
    setState(() {
      for (final line in _receivableLines) {
        final rem = line.remainingQuantity;
        _receiveQuantities[line.id] = rem;
        _controllers[line.id]?.text = rem.toString();
        _inlineErrors.remove(line.id);
      }
      _scanFeedback = null;
    });
  }

  void _clearAll() {
    setState(() {
      for (final line in _receivableLines) {
        _receiveQuantities[line.id] = 0;
        _controllers[line.id]?.text = '0';
        _inlineErrors.remove(line.id);
      }
      _scanFeedback = null;
    });
  }

  void _handleBarcodeSubmit(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return;

    _barcodeController.clear();
    _barcodeFocusNode.requestFocus();

    // 1. Search among receivable lines
    PurchaseOrderLineDetail? match;
    for (final line in _receivableLines) {
      final lineBarcode = (line.barcode ?? '').trim().toLowerCase();
      final lineSku = (line.sku ?? '').trim().toLowerCase();
      if (lineBarcode == query || lineSku == query) {
        match = line;
        break;
      }
    }

    if (match != null) {
      final current = _receiveQuantities[match.id] ?? 0;
      if (current >= match.remainingQuantity) {
        setState(() {
          _scanFeedback =
              'Only ${match!.remainingQuantity} units remain to be received.';
          _isScanError = true;
          _highlightedLineId = match.id;
        });
      } else {
        _updateLineQuantity(match.id, current + 1, match.remainingQuantity);
        final variantLabel = [
          match.color,
          match.size,
        ].where((s) => s != null && s.isNotEmpty).join(' / ');
        final descriptor = variantLabel.isEmpty
            ? match.productName
            : '${match.productName} $variantLabel';
        setState(() {
          _scanFeedback =
              '✓ $descriptor — ${_receiveQuantities[match!.id]} of ${match.remainingQuantity} selected';
          _isScanError = false;
          _highlightedLineId = match.id;
        });
      }
      return;
    }

    // 2. Check if item exists in PO but already fully received
    for (final line in _completedLines) {
      final lineBarcode = (line.barcode ?? '').trim().toLowerCase();
      final lineSku = (line.sku ?? '').trim().toLowerCase();
      if (lineBarcode == query || lineSku == query) {
        setState(() {
          _scanFeedback = 'This item has already been fully received.';
          _isScanError = true;
          _highlightedLineId = null;
        });
        return;
      }
    }

    // 3. Item not part of this PO
    setState(() {
      _scanFeedback = "This item isn't included in ${widget.po.poNumber}.";
      _isScanError = true;
      _highlightedLineId = null;
    });
  }

  void _proceedToReview() {
    if (_inlineErrors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Please correct the indicated quantities before reviewing.',
            style: GoogleFonts.inter(),
          ),
          backgroundColor: const Color(0xFFB83A28),
        ),
      );
      return;
    }

    if (_selectedUnitCount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Select at least one unit to receive.',
            style: GoogleFonts.inter(),
          ),
          backgroundColor: const Color(0xFF1E1C1A),
        ),
      );
      return;
    }

    // Re-use unresolved operation key if one exists, otherwise generate single key for session
    final bizId = widget.po.businessId.isNotEmpty
        ? widget.po.businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');
    final unresolved = PendingPurchaseOrderReceiptStore.instance
        .getUnresolvedForPo(
          purchaseOrderId: widget.po.id,
          businessId: bizId,
        );
    if (unresolved != null) {
      _idempotencyKey = unresolved.operationId;
    } else {
      _idempotencyKey ??= PurchasingRepository.generateIdempotencyKey();
    }

    setState(() {
      _serverErrorMessage = null;
      _step = _ReceiveStep.reviewConfirm;
    });
  }

  Future<void> _confirmReceipt() async {
    if (_isSubmitting) return;

    final canReceivePermission = AuthorizationService.instance.canAny(
      ['purchasing.receive', 'purchasing.manage'],
    );
    if (!canReceivePermission) {
      setState(() {
        _isSubmitting = false;
        _serverErrorMessage =
            'Permission denied: purchasing.receive required.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _serverErrorMessage = null;
    });

    final items = <ReceivePurchaseOrderLineInput>[];
    for (final line in _receivableLines) {
      final qty = _receiveQuantities[line.id] ?? 0;
      if (qty > 0) {
        items.add(
          ReceivePurchaseOrderLineInput(lineId: line.id, quantity: qty),
        );
      }
    }

    final bizId = widget.po.businessId.isNotEmpty
        ? widget.po.businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');
    final pendingItems = items
        .map((i) => {
              'lineId': i.lineId,
              'quantity': i.quantity,
            })
        .toList();

    try {
      await PendingPurchaseOrderReceiptStore.instance.recordInFlight(
        operationId: _idempotencyKey!,
        businessId: bizId,
        userId: AuthService.instance.currentUser?.id ?? '',
        purchaseOrderId: widget.po.id,
        destinationLocationId: widget.po.destinationLocationId ?? '',
        items: pendingItems,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _serverErrorMessage =
              'Cannot dispatch receipt: Failed to persist durable operation safely ($e).';
        });
      }
      return;
    }

    try {
      final result = await _repo.receivePurchaseOrderLines(
        purchaseOrderId: widget.po.id,
        idempotencyKey: _idempotencyKey!,
        items: items,
      );

      if (!mounted) {
        if (result.success || result.idempotentReplay) {
          await PendingPurchaseOrderReceiptStore.instance
              .markResolved(_idempotencyKey!);
        } else {
          await PendingPurchaseOrderReceiptStore.instance.markUncertain(
            _idempotencyKey!,
            'Interrupted receipt transaction',
          );
        }
        return;
      }

      if (result.success || result.idempotentReplay) {
        await PendingPurchaseOrderReceiptStore.instance
            .markResolved(_idempotencyKey!);
        // App-wide inventory & reporting broadcast
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        if (bizId.isNotEmpty) {
          ReportingRefreshCoordinator.instance.notifySalesDataChanged(
            businessId: bizId,
            locationId: widget.po.destinationLocationId,
          );
        }

        if (mounted) {
          Navigator.of(context).pop(true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFFBA8A55),
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Inventory received successfully.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF1E1C1A),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        widget.onReceiptSuccess?.call();
      } else {
        await PendingPurchaseOrderReceiptStore.instance.markUncertain(
          _idempotencyKey!,
          'Unable to receive inventory. Please try again.',
        );
        setState(() {
          _isSubmitting = false;
          _serverErrorMessage =
              'Unable to receive inventory. Please try again.';
        });
      }
    } on PurchasingException catch (e) {
      final isDefinitiveError = e is PurchaseOrderOverReceiptException ||
          e is PurchasingPermissionDeniedException ||
          e is PurchaseOrderNotFoundException ||
          e is PurchaseOrderNotReceivableException ||
          e is PurchaseOrderDestinationMissingException ||
          e is PurchaseOrderDestinationInactiveException;
      if (isDefinitiveError) {
        await PendingPurchaseOrderReceiptStore.instance.markRejected(
          _idempotencyKey!,
          e.userMessage,
        );
      } else {
        await PendingPurchaseOrderReceiptStore.instance.markUncertain(
          _idempotencyKey!,
          e.userMessage,
        );
      }
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _serverErrorMessage = e.userMessage;
      });
    } catch (e) {
      await PendingPurchaseOrderReceiptStore.instance.markUncertain(
        _idempotencyKey!,
        e.toString(),
      );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _serverErrorMessage =
            'Unable to process receiving request. Please verify network and try again.';
      });
    }
  }

  String _formatCurrency(int cents) {
    final amount = cents / 100;
    if (amount >= 1000) {
      return '₹${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!_isSubmitting) {
            Navigator.of(context).pop(false);
          }
        },
      },
      child: FocusScope(
        autofocus: true,
        child: PopScope(
          canPop: !_isSubmitting,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            child: Container(
              width: 720,
              constraints: const BoxConstraints(maxHeight: 760),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2A231A).withValues(alpha: 0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 20,
                        ),
                        child: _step == _ReceiveStep.adjustQuantities
                            ? _buildLineAdjustmentContent()
                            : _buildReviewContent(),
                      ),
                    ),
                    _buildFooter(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final isReview = _step == _ReceiveStep.reviewConfirm;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF8F5),
        border: Border(
          bottom: BorderSide(color: Color(0xFFEADBCA), width: 1.0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isReview ? 'Confirm Receipt' : 'Receive Items',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0EBE3),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        widget.po.poNumber,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF5E574E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      'Ship To:',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF7E766B),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.po.destinationLocationName ?? '—',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            color: const Color(0xFF7E766B),
            onPressed: _isSubmitting
                ? null
                : () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }

  Widget _buildLineAdjustmentContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_serverErrorMessage != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.pending_actions_rounded,
                  size: 18,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _serverErrorMessage!,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF92400E),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        // Barcode / Scanner Toolbar
        _buildScannerSection(),
        const SizedBox(height: 16),

        // Quick Actions Row: Receive All Remaining, Clear
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'Select quantities to receive (${_receivableLines.length} receivable items)',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF5E574E),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: _receiveAllRemaining,
                  icon: const Icon(Icons.done_all_rounded, size: 15),
                  label: const Text('Receive All Remaining'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFBA8A55),
                    side: const BorderSide(color: Color(0xFFBA8A55)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _clearAll,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF7E766B),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Receivable Items List
        if (_receivableLines.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Center(
              child: Text(
                'All items for this purchase order have already been received.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF5E574E),
                ),
              ),
            ),
          )
        else
          ..._receivableLines.map(_buildReceivableLineRow),

        // Optional Already Received Collapsed Section
        if (_completedLines.isNotEmpty) ...[
          const SizedBox(height: 16),
          Material(
            color: Colors.transparent,
            child: Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: _showAlreadyReceived,
                onExpansionChanged: (v) =>
                    setState(() => _showAlreadyReceived = v),
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Already Received (${_completedLines.length} items fully received)',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF7E766B),
                  ),
                ),
                children: _completedLines.map(_buildCompletedLineRow).toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildScannerSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE8DFD3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _isBarcodeMode = !_isBarcodeMode;
                    if (_isBarcodeMode) {
                      _scanFeedback = null;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _barcodeFocusNode.requestFocus();
                      });
                    }
                  });
                },
                icon: Icon(
                  _isBarcodeMode
                      ? Icons.qr_code_scanner_rounded
                      : Icons.crop_free_rounded,
                  size: 16,
                  color: _isBarcodeMode
                      ? Colors.white
                      : const Color(0xFF1E1C1A),
                ),
                label: Text(
                  _isBarcodeMode ? 'Scanning Active' : 'Scan Barcode',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _isBarcodeMode
                      ? const Color(0xFF1E1C1A)
                      : Colors.white,
                  foregroundColor: _isBarcodeMode
                      ? Colors.white
                      : const Color(0xFF1E1C1A),
                  side: BorderSide(
                    color: _isBarcodeMode
                        ? const Color(0xFF1E1C1A)
                        : const Color(0xFFDFD4C5),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _isBarcodeMode
                      ? 'Point scanner or type barcode/SKU and press Enter.'
                      : 'Enable scanning to receive items via hardware or camera barcode reader.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),
            ],
          ),
          if (_isBarcodeMode) ...[
            const SizedBox(height: 10),
            TextField(
              key: const Key('receive-barcode-input-field'),
              controller: _barcodeController,
              focusNode: _barcodeFocusNode,
              autofocus: true,
              textInputAction: TextInputAction.send,
              onSubmitted: _handleBarcodeSubmit,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF1E1C1A),
              ),
              decoration: InputDecoration(
                hintText: 'Scan barcode or enter exact SKU...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF9E9486),
                ),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                prefixIcon: const Icon(
                  Icons.barcode_reader,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                  onPressed: () =>
                      _handleBarcodeSubmit(_barcodeController.text),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Color(0xFFDFD4C5)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(
                    color: Color(0xFFBA8A55),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ],
          if (_scanFeedback != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _isScanError
                    ? const Color(0xFFFBF0EF)
                    : const Color(0xFFEBF7EE),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _isScanError
                      ? const Color(0xFFF0CAC5)
                      : const Color(0xFFBEE4C8),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isScanError
                        ? Icons.info_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 15,
                    color: _isScanError
                        ? const Color(0xFFA6392D)
                        : const Color(0xFF236E3F),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _scanFeedback!,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _isScanError
                            ? const Color(0xFFA6392D)
                            : const Color(0xFF236E3F),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReceivableLineRow(PurchaseOrderLineDetail line) {
    final qty = _receiveQuantities[line.id] ?? 0;
    final inlineError = _inlineErrors[line.id];
    final isHighlighted = _highlightedLineId == line.id;
    final variantLabel = [
      line.color,
      line.size,
    ].where((s) => s != null && s.isNotEmpty).join(' / ');

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isHighlighted ? const Color(0xFFFDFBF7) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: inlineError != null
              ? const Color(0xFFE07A6B)
              : (isHighlighted
                    ? const Color(0xFFBA8A55)
                    : const Color(0xFFEDE5DA)),
          width: inlineError != null || isHighlighted ? 1.3 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: SafeImage(
                    source: line.imageUrl,
                    fallbackIcon: Icons.checkroom_rounded,
                    fallbackColor: const Color(0xFFF5EFEB),
                    iconColor: const Color(0xFFBA8A55),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Title, attributes, SKU
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (variantLabel.isNotEmpty) variantLabel,
                        if (line.sku != null && line.sku!.isNotEmpty)
                          'SKU: ${line.sku}',
                        if (line.barcode != null && line.barcode!.isNotEmpty)
                          'Barcode: ${line.barcode}',
                      ].join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF7E766B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),

              // Quantities Summary: Ordered, Received, Remaining
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _buildMetricChip('Ordered', line.orderedQuantity.toString()),
                  _buildMetricChip(
                    'Received',
                    line.receivedQuantity.toString(),
                  ),
                  _buildMetricChip(
                    'Remaining',
                    line.remainingQuantity.toString(),
                    isHighlight: true,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFF1EAE0)),
          const SizedBox(height: 10),

          // Quantity controls row: "Receive Now" [-] [10] [+]
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Receive Now',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF3E3832),
                ),
              ),
              Row(
                children: [
                  // Decrement
                  IconButton(
                    icon: const Icon(Icons.remove_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF5EFEB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    onPressed: qty > 0
                        ? () => _updateLineQuantity(
                            line.id,
                            qty - 1,
                            line.remainingQuantity,
                          )
                        : null,
                  ),
                  const SizedBox(width: 6),

                  // Numeric field
                  SizedBox(
                    width: 64,
                    height: 34,
                    child: TextField(
                      controller: _controllers[line.id],
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide(
                            color: inlineError != null
                                ? const Color(0xFFE07A6B)
                                : const Color(0xFFDFD4C5),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide(
                            color: inlineError != null
                                ? const Color(0xFFB83A28)
                                : const Color(0xFFBA8A55),
                            width: 1.4,
                          ),
                        ),
                      ),
                      onChanged: (text) {
                        final parsed = int.tryParse(text) ?? 0;
                        _updateLineQuantity(
                          line.id,
                          parsed,
                          line.remainingQuantity,
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Increment
                  IconButton(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF5EFEB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    onPressed: () => _updateLineQuantity(
                      line.id,
                      qty + 1,
                      line.remainingQuantity,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Inline validation error message
          if (inlineError != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                inlineError,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFB83A28),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricChip(
    String label,
    String value, {
    bool isHighlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: isHighlight ? const Color(0xFFFFF3E6) : const Color(0xFFFAF7F2),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isHighlight
              ? const Color(0xFFF7D8B5)
              : const Color(0xFFEADBCA),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isHighlight
                  ? const Color(0xFFB56A18)
                  : const Color(0xFF1E1C1A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedLineRow(PurchaseOrderLineDetail line) {
    final variantLabel = [
      line.color,
      line.size,
    ].where((s) => s != null && s.isNotEmpty).join(' / ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEDE5DA)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 16,
            color: Color(0xFF236E3F),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${line.productName}${variantLabel.isNotEmpty ? ' ($variantLabel)' : ''}',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),
          Text(
            '${line.receivedQuantity}/${line.orderedQuantity} Received',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF236E3F),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewContent() {
    final linesToReceive = _receivableLines
        .where((l) => (_receiveQuantities[l.id] ?? 0) > 0)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFEADBCA)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Review incoming receipt before committing inventory update.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF3E3832),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Once confirmed, this receipt will update warehouse ledger balances atomically and record permanent receipt history.',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF7E766B),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Items breakdown
        Text(
          'Items to Receive (${linesToReceive.length} lines)',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E1C1A),
          ),
        ),
        const SizedBox(height: 10),

        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFEDE5DA)),
          ),
          child: Column(
            children: [
              ...linesToReceive.map((line) {
                final qty = _receiveQuantities[line.id] ?? 0;
                final variantLabel = [
                  line.color,
                  line.size,
                ].where((s) => s != null && s.isNotEmpty).join(' / ');
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFEDE5DA), width: 1.0),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          width: 32,
                          height: 32,
                          child: SafeImage(
                            source: line.imageUrl,
                            fallbackIcon: Icons.checkroom_rounded,
                            fallbackColor: const Color(0xFFF5EFEB),
                            iconColor: const Color(0xFFBA8A55),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.productName,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                            if (variantLabel.isNotEmpty || line.sku != null)
                              Text(
                                [
                                  if (variantLabel.isNotEmpty) variantLabel,
                                  if (line.sku != null) line.sku,
                                ].join(' • '),
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF7E766B),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEBF7EE),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFBEE4C8)),
                        ),
                        child: Text(
                          '+$qty',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF236E3F),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),

        // Error message if server conflict or failure
        if (_serverErrorMessage != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFBF0EF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF0CAC5)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: Color(0xFFA6392D),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _serverErrorMessage!,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFFA6392D),
                      height: 1.4,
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

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF8F5),
        border: Border(top: BorderSide(color: Color(0xFFEADBCA), width: 1.0)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          // Left: Receive summary
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'RECEIVE SUMMARY',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: const Color(0xFF8A8275),
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_selectedLineCount ${_selectedLineCount == 1 ? 'line' : 'lines'} • $_selectedUnitCount ${_selectedUnitCount == 1 ? 'unit' : 'units'}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E1C1A),
                    ),
                  ),
                  if (_selectedEstimatedValueCents > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '• ${_formatCurrency(_selectedEstimatedValueCents)}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFFBA8A55),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          // Right: Action buttons
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_step == _ReceiveStep.reviewConfirm) ...[
                OutlinedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          setState(() {
                            _serverErrorMessage = null;
                            _step = _ReceiveStep.adjustQuantities;
                          });
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1E1C1A),
                    side: const BorderSide(color: Color(0xFFDFD4C5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Back',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _isSubmitting ? null : _confirmReceipt,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1F7A46),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Confirm Receipt',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ] else ...[
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF5E574E),
                    side: const BorderSide(color: Color(0xFFDFD4C5)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _selectedUnitCount > 0 && _inlineErrors.isEmpty
                      ? _proceedToReview
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E1C1A),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFE2DDD7),
                    disabledForegroundColor: const Color(0xFF9E9486),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Review Receipt',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded, size: 15),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
