import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../data/transfers_repository.dart';
import '../../data/pending_transfer_operation_store.dart';

class ReceiveItemData {
  ReceiveItemData({
    this.lineId,
    required this.name,
    required this.sku,
    required this.category,
    required this.unit,
    required this.expectedQty,
    required this.receivedQty,
    int? baselineReceivedQty,
    this.recoveredQty = 0,
    required this.conditionStatus,
    required this.imageAsset,
    this.isSelected = false,
  }) : baselineReceivedQty = baselineReceivedQty ?? receivedQty;

  final String? lineId;
  final String name;
  final String sku;
  final String category;
  final String unit;
  final int expectedQty;
  final int baselineReceivedQty;
  int receivedQty;
  int recoveredQty;
  String conditionStatus;
  final String imageAsset;
  bool isSelected;

  int get additionalCredit =>
      (receivedQty > baselineReceivedQty) ? (receivedQty - baselineReceivedQty) : 0;

  int get accountedQty =>
      (receivedQty >= 0 ? receivedQty : baselineReceivedQty) + recoveredQty;

  int get outstandingQty =>
      (expectedQty - accountedQty) > 0 ? (expectedQty - accountedQty) : 0;

  int get variance => accountedQty - expectedQty;

  double get variancePercent =>
      expectedQty > 0 ? ((accountedQty - expectedQty) / expectedQty) * 100 : 0.0;
}

class ReceiveTransferView extends StatefulWidget {
  const ReceiveTransferView({
    super.key,
    this.transferId = '',
    this.supplier = '',
    this.categoriesCount = '',
    this.expectedDelivery = '',
    this.receivedBy = '',
    this.logTimestamp = '',
    this.status = 'In Receiving',
    this.sourceName = '',
    this.sourceDetails = '',
    this.destName = '',
    this.destDetails = '',
    this.createdBy = '',
    this.createdOn = '',
    this.initialItems,
    this.repository,
    this.onViewTransfer,
    this.onCompleteReceiving,
    this.onPrintReport,
    this.onSaveDraft,
    this.onNavigateBack,
    this.authorizationService,
  });

  final VoidCallback? onNavigateBack;

  final TransfersRepository? repository;
  final AuthorizationService? authorizationService;
  final List<ReceiveItemData>? initialItems;
  final String transferId;
  final String supplier;
  final String categoriesCount;
  final String expectedDelivery;
  final String receivedBy;
  final String logTimestamp;
  final String status;
  final String sourceName;
  final String sourceDetails;
  final String destName;
  final String destDetails;
  final String createdBy;
  final String createdOn;
  final VoidCallback? onViewTransfer;
  final VoidCallback? onCompleteReceiving;
  final VoidCallback? onPrintReport;
  final VoidCallback? onSaveDraft;

  /// Pure mapping from database stock_transfer_lines into ReceiveItemData.
  /// Preserves exact transfer-line UUIDs and existing cumulative received counts.
  static List<ReceiveItemData> mapLinesToReceiveItems(List<dynamic> rawLines) {
    return rawLines.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      final received = (map['received_quantity'] as num?)?.toInt() ?? 0;
      return ReceiveItemData(
        lineId: map['id']?.toString(),
        name: map['product_name']?.toString() ?? 'Unnamed Item',
        sku: map['sku']?.toString() ?? 'NO-SKU',
        category: 'Inventory Transfer',
        unit: 'pcs',
        expectedQty: (map['quantity'] as num?)?.toInt() ?? 0,
        receivedQty: received,
        baselineReceivedQty: received,
        recoveredQty: (map['recovered_quantity'] as num?)?.toInt() ?? 0,
        conditionStatus: 'Good Condition',
        imageAsset: '',
      );
    }).toList();
  }

  @override
  State<ReceiveTransferView> createState() => _ReceiveTransferViewState();
}

class _ReceiveTransferViewState extends State<ReceiveTransferView> {
  TransfersRepository get _repo => widget.repository ?? TransfersRepository.instance;
  bool get _canManage {
    if (widget.authorizationService != null) {
      return widget.authorizationService!.can('transfers.manage');
    }
    return AuthorizationService.instance.can('transfers.manage');
  }
  bool _isSubmittingReceipt = false;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isNotFound = false;
  int _loadGeneration = 0;
  int _contextGeneration = 0;
  late String _currentStatus;
  late String _sourceName;
  late String _destName;
  bool _selectAll = false;
  bool _aiAutoMatchActive = true;
  late final TextEditingController _discrepancyNotesController;
  late List<ReceiveItemData> _items;
  final Map<int, TextEditingController> _qtyControllers = {};

  PendingTransferOperation? _unresolvedOp;
  bool _hasForeignLock = false;
  bool _isReconciling = false;
  String? _reconciliationMessage;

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

  final List<String> _conditionOptions = [
    'Good Condition',
    '8 Missing',
    'Missing',
    'Damaged',
    'Wrong Item',
  ];

  bool get _isTerminalStatus {
    final s = _currentStatus.trim().toLowerCase();
    return s == 'received' || s == 'completed' || s == 'cancelled';
  }

  @override
  void initState() {
    super.initState();
    _currentStatus = widget.status;
    _sourceName = widget.sourceName;
    _destName = widget.destName;
    _discrepancyNotesController = TextEditingController();
    CurrentBusinessService.instance.addListener(_handleBusinessServiceChange);
    _checkUnresolvedOperation();

    if (widget.initialItems != null && widget.initialItems!.isNotEmpty) {
      _items = List<ReceiveItemData>.from(widget.initialItems!);
      _syncControllers();
    } else if (widget.transferId.isNotEmpty) {
      _items = [];
      _loadTransferDetails();
    } else {
      _items = [];
    }
  }

  @override
  void didUpdateWidget(ReceiveTransferView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transferId != widget.transferId) {
      _contextGeneration++;
      _checkUnresolvedOperation();
      if (widget.initialItems != null && widget.initialItems!.isNotEmpty) {
        setState(() {
          _items = List<ReceiveItemData>.from(widget.initialItems!);
          _syncControllers();
        });
      } else if (widget.transferId.isNotEmpty) {
        _loadTransferDetails();
      }
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_handleBusinessServiceChange);
    _discrepancyNotesController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _handleBusinessServiceChange() {
    if (mounted) {
      setState(() {
        _contextGeneration++;
        _checkUnresolvedOperation();
      });
      if (widget.initialItems == null || widget.initialItems!.isEmpty) {
        _loadTransferDetails();
      }
    }
  }

  Future<void> _loadTransferDetails() async {
    final targetId = widget.transferId.trim();
    if (targetId.isEmpty) return;

    final bizId = CurrentBusinessService.instance.currentBusinessId;
    _loadGeneration++;
    final gen = _loadGeneration;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isNotFound = false;
    });

    try {
      final details = await _repo.getTransferDetails(
        transferId: targetId,
        businessId: bizId,
      );

      if (!mounted || _loadGeneration != gen) return;
      if (CurrentBusinessService.instance.currentBusinessId != bizId) return;

      if (details == null) {
        setState(() {
          _isLoading = false;
          _isNotFound = true;
          _items = [];
        });
        return;
      }

      final rawLines = details['lines'] as List? ?? [];
      final loadedItems = ReceiveTransferView.mapLinesToReceiveItems(rawLines);

      setState(() {
        _isLoading = false;
        _isNotFound = false;
        _currentStatus = details['status']?.toString() ?? widget.status;
        _sourceName = (details['source'] as Map?)?['name']?.toString() ?? widget.sourceName;
        _destName = (details['dest'] as Map?)?['name']?.toString() ?? widget.destName;
        _items = loadedItems;
        _syncControllers();
      });
    } catch (e) {
      if (!mounted || _loadGeneration != gen) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '').replaceAll('StateError: ', '');
      });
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
      final details = await _repo.getTransferDetails(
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
      final rawLines = details['lines'] as List? ?? [];

      bool confirmed = false;

      if (op.operationType == 'receive_all') {
        if (serverStatus == 'received' || serverStatus == 'completed') {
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
      } else if (op.operationType == 'receive') {
        final payloadLines = (op.payload['lines'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        // Terminal receipt status alone must NOT confirm an unmatched cumulative receipt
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

        final loadedItems = ReceiveTransferView.mapLinesToReceiveItems(rawLines);
        setState(() {
          _isReconciling = false;
          _unresolvedOp = null;
          _reconciliationMessage = null;
          _currentStatus = details['status']?.toString() ?? _currentStatus;
          _items = loadedItems;
          _syncControllers();
        });
        if (mounted) {
          ScaffoldMessenger.of(context).clearSnackBars();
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
        // Read shows old state or values do not match
        setState(() {
          _isReconciling = false;
          _reconciliationMessage =
              'Authoritative read shows previous line values. Uncertainty retained to protect against double-crediting. You may re-check outcome or consult server logs.';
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
                    'Transfer ${widget.transferId} is currently locked by an unresolved receipt operation from another user session. Mutations are locked until that operation is reconciled.',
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
                      'Unresolved Receipt Operation ($statusLabel)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A pending receipt ($opShort...) was dispatched but completion could not be confirmed. Mutations are locked to prevent duplicate receipt credit. Click "Check Outcome" to reconcile with server state.',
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

  void _syncControllers() {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    _qtyControllers.clear();
    for (int i = 0; i < _items.length; i++) {
      _qtyControllers[i] = TextEditingController(
        text: '${_items[i].receivedQty}',
      );
    }
  }

  int get _totalExpected =>
      _items.fold<int>(0, (sum, i) => sum + i.expectedQty);

  int get _totalReceived =>
      _items.fold<int>(0, (sum, i) => sum + (i.receivedQty >= 0 ? i.receivedQty : i.baselineReceivedQty));

  int get _totalAdditionalCredit =>
      _items.fold<int>(0, (sum, i) => sum + i.additionalCredit);

  int get _totalAccounted =>
      _items.fold<int>(0, (sum, i) => sum + i.accountedQty);

  int get _totalOutstanding =>
      _items.fold<int>(0, (sum, i) => sum + i.outstandingQty);

  int get _totalVariance => _totalAccounted - _totalExpected;

  int get _verifiedCount =>
      _items.where((i) => i.isSelected || i.receivedQty > 0).length;

  void _toggleSelectAll(bool? val) {
    setState(() {
      _selectAll = val ?? false;
      for (final item in _items) {
        item.isSelected = _selectAll;
      }
    });
  }

  void _showScanItemsModal() {
    final skuController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.qr_code_scanner_rounded,
                color: Color(0xFFB45309),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Barcode & SKU Scanner',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
                Text(
                  'Main Facility (Zone A)',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 140,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.barcode_reader,
                    size: 46,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Point scanner at item barcode or label',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Camera active • Auto-detecting code format',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: skuController,
              decoration: InputDecoration(
                hintText: 'Enter SKU manually (e.g. SLK-PL-M85)',
                hintStyle: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF94A3B8),
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF94A3B8),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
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
                color: const Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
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
                        'Barcode verified and matched with purchase order item.',
                        style: GoogleFonts.inter(fontSize: 13),
                      ),
                    ],
                  ),
                  backgroundColor: const Color(0xFF181513),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: const Text('Verify SKU'),
          ),
        ],
      ),
    );
  }



  void _showAiSuggestionsModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                border: Border.all(color: const Color(0xFFFDE68A)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'ThreadStock AI Receiving Insights',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFFB45309),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI Auto-Match analyzed purchase order PO-0847 against supplier advance shipping notice.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF78350F),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _buildSuggestionRow(
                icon: Icons.check_circle_outline_rounded,
                iconColor: const Color(0xFF16A34A),
                title: 'Silk Fabric Match: 100%',
                description:
                    '500 Meters of Premium Raw Silk Blend matches Lot #IT-8841 exactly with no dimensional variance.',
              ),
              const SizedBox(height: 12),
              _buildSuggestionRow(
                icon: Icons.warning_amber_rounded,
                iconColor: const Color(0xFFD97706),
                title: 'Worsted Wool Discrepancy: -8 Kgs',
                description:
                    'Expected 350 Kgs, scanned 342 Kgs. Freight carrier noted Box 4 seal damage at customs checkpoint.',
              ),
              const SizedBox(height: 12),
              _buildSuggestionRow(
                icon: Icons.lightbulb_outline_rounded,
                iconColor: const Color(0xFF2563EB),
                title: 'Recommended Action',
                description:
                    'Accept 342 Kgs as Partial, generate Carrier Damage Claim #CC-842, and auto-credit vendor invoice by €360.00.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Dismiss',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'AI recommendations applied to receipt ledger.',
                  ),
                  backgroundColor: Color(0xFF181513),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Apply AI Actions'),
          ),
        ],
      ),
    );
  }

  Widget _buildSuggestionRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: iconColor, size: 18),
        const SizedBox(width: 10),
        Expanded(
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
              const SizedBox(height: 2),
              Text(
                description,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF4B5563),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _validateReceiptSafety({required bool isReceiveAll}) {
    if (!_canManage) {
      return 'Unauthorized: transfer management permission required.';
    }
    if (_isTerminalStatus) {
      return 'Cannot receive transfer: transfer is already in ${_currentStatus.toUpperCase()} status.';
    }
    if (_items.isEmpty) {
      return 'Cannot submit receipt with no line items present.';
    }

    for (int i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (!isReceiveAll) {
        final ctrl = _qtyControllers[i];
        final visibleText = ctrl?.text.trim() ?? '';
        if (visibleText.isEmpty) {
          item.receivedQty = -1;
          return "Validation error: received quantity for '${item.name}' cannot be empty.";
        }
        final parsed = int.tryParse(visibleText);
        if (parsed == null) {
          item.receivedQty = -1;
          return "Validation error: received quantity '$visibleText' for '${item.name}' is not a valid number.";
        }
        if (parsed < 0) {
          item.receivedQty = -1;
          return "Validation error: received quantity cannot be negative for '${item.name}'.";
        }
        if (parsed < item.baselineReceivedQty) {
          return "Validation error: cumulative received ($parsed) cannot decrease below previously credited baseline (${item.baselineReceivedQty}) for '${item.name}'.";
        }
        final maxPermissible = item.expectedQty - item.recoveredQty;
        if (parsed > maxPermissible) {
          return "Validation error: cumulative received ($parsed) exceeds maximum permissible quantity ($maxPermissible) for '${item.name}'.";
        }
        item.receivedQty = parsed;
      }

      final lid = item.lineId?.trim();
      if (!isReceiveAll && (lid == null || lid.isEmpty || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(lid))) {
        return "Submission blocked: Line item '${item.name}' (${item.sku}) is missing a valid line UUID. Cannot submit malformed receipt payload.";
      }
    }

    final hasUnsupportedCondition = _items.any(
      (i) =>
          (isReceiveAll || i.receivedQty > 0) &&
          (i.conditionStatus.toLowerCase().contains('damaged') ||
              i.conditionStatus.toLowerCase().contains('wrong')),
    );
    if (hasUnsupportedCondition) {
      if (isReceiveAll) {
        return 'Cannot receive all remaining: items marked as damaged or wrong item cannot be credited to available stock. Resolve damaged items before completing receipt.';
      } else {
        return 'Cannot submit receipt: damaged or wrong items cannot be received into available stock. Please set received quantity to 0 or condition to Good Condition.';
      }
    }

    return null;
  }

  void _showCompleteReceivingModal() {
    if (_isSubmittingReceipt || _isLoading) return;

    final validationError = _validateReceiptSafety(isReceiveAll: false);
    if (validationError != null) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: const Color(0xFFDC2626),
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
      ScaffoldMessenger.of(context).clearSnackBars();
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              color: Color(0xFF16A34A),
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Complete Receipt for ${widget.transferId}',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Completing this receipt will credit $_totalAdditionalCredit additional available unit(s) to $_destName inventory (Cumulative received: $_totalReceived, Outstanding: $_totalOutstanding).',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: const Color(0xFF374151),
                height: 1.4,
              ),
            ),
            if (_totalVariance < 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Variance Notice: ${_totalVariance.abs()} unit(s) recorded as discrepancy under receiving manifest.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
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
              if (_isSubmittingReceipt) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  _canManage &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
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

              // Immediately before mutation: re-validate safety and visible input
              final preMutationError = _validateReceiptSafety(isReceiveAll: false);
              if (preMutationError != null) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(preMutationError),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Acquire handler busy lock BEFORE first await to eliminate race windows
              setState(() {
                _isSubmittingReceipt = true;
              });

              final receipts = _items.map((i) => {
                'line_id': i.lineId!.trim(),
                'received_quantity': i.receivedQty,
              }).toList();

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive',
                  payload: {'lines': receipts},
                  baseline: {
                    'status': _currentStatus,
                    'lines': _items.map((i) => {
                      'lineId': i.lineId,
                      'baselineReceivedQty': i.baselineReceivedQty,
                    }).toList(),
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
                  });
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
              final postPersistBiz = CurrentBusinessService.instance.currentBusinessId;
              final postPersistLocGen = CurrentBusinessService.instance.locationGeneration;
              final postPersistUid = AuthService.instance.currentUser?.id;
              final postPersistPerm = _canManage;

              if (!mounted ||
                  postPersistBiz != capturedBizId ||
                  postPersistLocGen != capturedLocationGen ||
                  postPersistUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPersistPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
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
                final res = await _repo.receiveTransfer(
                  widget.transferId,
                  lineReceipts: receipts,
                );

                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                // Guard stale success callbacks
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }

                final rpcStatus = res['status']?.toString();
                final isPartial = (rpcStatus != null && rpcStatus == 'in_transit') ||
                    (_totalOutstanding > 0);
                final msg = isPartial
                    ? 'Partial receipt processed for ${widget.transferId} ($_totalAdditionalCredit additional units credited). Transfer remains in transit.'
                    : 'Receipt for ${widget.transferId} completed successfully ($_totalAdditionalCredit additional units credited).';

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCompleteReceiving?.call();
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
                      ? 'Receipt rejected: ${e.toString().replaceAll('Exception: ', '')}'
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
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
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
            child: const Text('Confirm Receipt'),
          ),
        ],
      ),
    );
  }

  void _showPrintReportModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            const Icon(
              Icons.print_outlined,
              color: Color(0xFF181513),
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Receiving Report Preview',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'THREADSTOCK RECEIVING MANIFEST',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'PO: ${widget.transferId} • Supplier: ${widget.supplier}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'Location: ${widget.destName} (${widget.destDetails})',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'Logged By: ${widget.receivedBy} on ${widget.logTimestamp}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const Divider(height: 20),
                    for (final item in _items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item.name,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${item.receivedQty}/${item.expectedQty} ${item.unit} (${item.conditionStatus})',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Units Received:',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$_totalReceived / $_totalExpected Units',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF16A34A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Print job sent to thermal warehouse printer.'),
                  backgroundColor: Color(0xFF181513),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            icon: const Icon(Icons.print, size: 16),
            label: const Text('Print Manifest'),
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
    );
  }

  bool get _hasDirtyReceiptState => _items.any((i) => i.receivedQty > 0);

  Future<void> _handleNavigateBack() async {
    if (_isSubmittingReceipt) return;
    if (_hasDirtyReceiptState) {
      final shouldDiscard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: const Text('Discard Unsaved Receiving Progress?'),
          content: const Text(
            'You have recorded item receipts that have not been submitted. Navigating away will lose these unsaved counts.',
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
    return PopScope(
      canPop: !_isSubmittingReceipt && !_hasDirtyReceiptState,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_isSubmittingReceipt) return;
        final shouldDiscard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: const Text('Discard Unsaved Receiving Progress?'),
            content: const Text(
              'You have recorded item receipts that have not been submitted. Navigating away will lose these unsaved counts.',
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
      child: _isLoading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 80),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(
                      key: Key('receive_transfer_loading_indicator'),
                      color: Color(0xFFBA8A55),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Loading transfer manifest...',
                      style: TextStyle(color: Color(0xFF6B7280), fontSize: 14),
                    ),
                  ],
                ),
              ),
            )
          : _errorMessage != null
              ? _buildErrorView()
              : _isNotFound
                  ? _buildNotFoundView()
                  : SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_unresolvedOp != null) ...[
              _buildUnresolvedBanner(),
              const SizedBox(height: 16),
            ],
            // 1. Top Page Header: Title + Subtitle + AI Auto-Match Button
            _buildTopHeader(),
            const SizedBox(height: 20),

            // 2. Info Cards Row (4 cards in a row)
            _buildInfoCardsRow(),
            const SizedBox(height: 24),

            // 3. Responsive 2-column layout (Table + AI Helper on Left, Receipt Summary on Right)
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1060;

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Left Column (Wide)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildScanAndVerifyCard(),
                            const SizedBox(height: 20),
                            _buildAiHelperCard(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),

                      // Right Column (Sidebar ~350px width)
                      SizedBox(
                        width: 350,
                        child: Column(
                          children: [
                            _buildReceiptSummaryCard(),
                            const SizedBox(height: 16),
                            _buildDiscrepancyNotesCard(),
                            const SizedBox(height: 16),
                            _buildLogReceivedByCard(),
                            const SizedBox(height: 16),
                            _buildActionButtons(),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                // Stacked for narrow/mobile
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildScanAndVerifyCard(),
                    const SizedBox(height: 20),
                    _buildAiHelperCard(),
                    const SizedBox(height: 24),
                    _buildReceiptSummaryCard(),
                    const SizedBox(height: 16),
                    _buildDiscrepancyNotesCard(),
                    const SizedBox(height: 16),
                    _buildLogReceivedByCard(),
                    const SizedBox(height: 16),
                    _buildActionButtons(),
                  ],
                );
              },
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  // 1. Top Page Header
  Widget _buildTopHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _handleNavigateBack,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Receiving Workflow',
                style: GoogleFonts.inter(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Scan, verify and record incoming items against the purchase order.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),

        // AI Auto-Match Active Badge / Button
        InkWell(
          onTap: () {
            setState(() {
              _aiAutoMatchActive = !_aiAutoMatchActive;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  _aiAutoMatchActive
                      ? 'AI Auto-Match enabled for PO items.'
                      : 'AI Auto-Match paused. Manual entry active.',
                ),
                backgroundColor: const Color(0xFF181513),
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: _aiAutoMatchActive
                  ? const Color(0xFFFFFBEB)
                  : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _aiAutoMatchActive
                    ? const Color(0xFFFDE68A)
                    : const Color(0xFFE5E7EB),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: _aiAutoMatchActive
                      ? const Color(0xFFD97706)
                      : const Color(0xFF9CA3AF),
                ),
                const SizedBox(width: 8),
                Text(
                  _aiAutoMatchActive
                      ? 'AI Auto-Match Active'
                      : 'AI Auto-Match Inactive',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _aiAutoMatchActive
                        ? const Color(0xFFB45309)
                        : const Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // 2. Info Cards Row
  Widget _buildInfoCardsRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 720;
        final card1 = _buildInfoCardItem(
          icon: Icons.receipt_long_outlined,
          title: widget.transferId,
          subtitle: 'Purchase Order',
        );
        final routeText = _sourceName.isNotEmpty && _destName.isNotEmpty
            ? '$_sourceName → $_destName'
            : (_sourceName.isNotEmpty ? _sourceName : widget.supplier);
        final card2 = _buildInfoCardItem(
          icon: Icons.storefront_outlined,
          title: routeText,
          subtitle: _destName.isNotEmpty ? 'Transfer Route' : 'Supplier',
        );
        final card3 = _buildInfoCardItem(
          icon: Icons.inventory_2_outlined,
          title: widget.categoriesCount,
          subtitle: 'Expected Items',
        );
        final card4 = _buildInfoCardItem(
          icon: Icons.calendar_today_outlined,
          title: widget.expectedDelivery,
          subtitle: 'Expected Delivery',
        );

        if (isCompact) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 14),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 14),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: card1),
            const SizedBox(width: 16),
            Expanded(child: card2),
            const SizedBox(width: 16),
            Expanded(child: card3),
            const SizedBox(width: 16),
            Expanded(child: card4),
          ],
        );
      },
    );
  }

  Widget _buildInfoCardItem({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFFFBF4EB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: const Color(0xFF92400E)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B7280),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 3. Scan and Verify Items Card
  Widget _buildScanAndVerifyCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header inside card
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan and Verify Items',
                        style: GoogleFonts.inter(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Scan barcodes or manually enter quantities to verify received items.',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Row(
                  children: [
                    // Scan Barcode Button
                    OutlinedButton.icon(
                      onPressed: _showScanItemsModal,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                      label: const Text('Scan Barcode'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1F2937),
                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        textStyle: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                  ],
                ),
              ],
            ),
          ),

          // Divider before table
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Checkbox(
                    value: _selectAll,
                    onChanged: _toggleSelectAll,
                    activeColor: const Color(0xFFD97706),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 24,
                  child: Text(
                    '#',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 5,
                  child: Text(
                    'Item Details',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: Text(
                    'Expected',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 80,
                  child: Text(
                    'Received',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    'Variance',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: Text(
                    'Condition Status',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                const SizedBox(
                  width: 50,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Table Rows
          if (_items.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40),
              alignment: Alignment.center,
              child: Column(
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 36,
                    color: Color(0xFFCBD5E1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No items to receive',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Incoming items from approved purchase orders or transfer orders will appear here.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            )
          else
            for (int i = 0; i < _items.length; i++) ...[
              _buildTableRow(i),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ],

          // Dashed Scan Container
          Padding(
            padding: const EdgeInsets.all(20),
            child: _buildDashedScanButton(),
          ),
        ],
      ),
    );
  }

  Widget _buildTableRow(int index) {
    final item = _items[index];
    final isGood = item.conditionStatus == 'Good Condition';
    final hasVariance = item.variance != 0;

    return ThreadStockHoverRow(
      isSelected: item.isSelected,
      defaultColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          // Checkbox
          SizedBox(
            width: 28,
            child: Checkbox(
              value: item.isSelected,
              onChanged: (val) {
                setState(() {
                  item.isSelected = val ?? false;
                  _selectAll = _items.every((it) => it.isSelected);
                });
              },
              activeColor: const Color(0xFFD97706),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Index #
          SizedBox(
            width: 24,
            child: Text(
              '${index + 1}',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF6B7280),
              ),
            ),
          ),
          const SizedBox(width: 16),

          // Item Details: Thumbnail + Name + SKU + Category
          Expanded(
            flex: 5,
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 44,
                    height: 44,
                    color: const Color(0xFFF3F4F6),
                    child: Image.asset(
                      item.imageAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.image, color: Color(0xFF94A3B8)),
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
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF111827),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.sku,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                          ),
                          if (item.category.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                item.category,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF9CA3AF),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Expected
          SizedBox(
            width: 100,
            child: Text(
              '${item.expectedQty} ${item.unit}',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF111827),
              ),
            ),
          ),

          // Received (Editable Field)
          SizedBox(
            width: 80,
            child: Container(
              height: 36,
              width: 58,
              alignment: Alignment.centerLeft,
              child: TextFormField(
                controller: _qtyControllers[index],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(
                      color: Color(0xFFD97706),
                      width: 1.5,
                    ),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
                onChanged: (val) {
                  final trimmed = val.trim();
                  final parsed = int.tryParse(trimmed);
                  setState(() {
                    if (parsed == null || parsed < 0) {
                      item.receivedQty = -1;
                    } else {
                      item.receivedQty = parsed;
                      if (item.conditionStatus.toLowerCase().contains('missing') ||
                          item.conditionStatus == 'Good Condition') {
                        if (item.outstandingQty > 0) {
                          item.conditionStatus = '${item.outstandingQty} Missing';
                        } else {
                          item.conditionStatus = 'Good Condition';
                        }
                      }
                    }
                  });
                },
              ),
            ),
          ),

          // Variance
          SizedBox(
            width: 90,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  hasVariance ? '${item.variance}' : '0',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: item.variance < 0
                        ? const Color(0xFFDC2626)
                        : (item.variance > 0
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF16A34A)),
                  ),
                ),
                Text(
                  item.variance < 0
                      ? '(${item.variancePercent.toStringAsFixed(1)}%)'
                      : (item.variance > 0
                            ? '(+${item.variancePercent.toStringAsFixed(1)}%)'
                            : '(0%)'),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: item.variance < 0
                        ? const Color(0xFFDC2626)
                        : (item.variance > 0
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF16A34A)),
                  ),
                ),
              ],
            ),
          ),

          // Condition Status (Dropdown Pill Badge)
          SizedBox(
            width: 140,
            child: PopupMenuButton<String>(
              onSelected: (status) {
                setState(() {
                  item.conditionStatus = status;
                });
              },
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              color: Colors.white,
              itemBuilder: (ctx) => _conditionOptions.map((st) {
                return PopupMenuItem<String>(
                  value: st,
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: st == 'Good Condition'
                              ? const Color(0xFF16A34A)
                              : (st.contains('Missing')
                                    ? const Color(0xFFD97706)
                                    : const Color(0xFFDC2626)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        st,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isGood
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isGood
                        ? const Color(0xFFBBF7D0)
                        : const Color(0xFFFDE68A),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isGood
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFD97706),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        item.conditionStatus,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isGood
                              ? const Color(0xFF15803D)
                              : const Color(0xFFB45309),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: isGood
                          ? const Color(0xFF15803D)
                          : const Color(0xFFB45309),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Actions (...)
          SizedBox(
            width: 50,
            child: Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: Color(0xFF6B7280),
                  size: 20,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                color: Colors.white,
                onSelected: (val) {
                  if (val == 'match_full') {
                    setState(() {
                      item.receivedQty = item.expectedQty;
                      _qtyControllers[index]?.text = '${item.receivedQty}';
                      item.conditionStatus = 'Good Condition';
                    });
                  } else if (val == 'report_damaged') {
                    setState(() {
                      item.conditionStatus = 'Damaged';
                    });
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'match_full',
                    child: Text(
                      'Match Full Expected Qty',
                      style: GoogleFonts.inter(fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'report_damaged',
                    child: Text(
                      'Mark Item Damaged',
                      style: GoogleFonts.inter(fontSize: 13),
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

  // Dashed Scan Container
  Widget _buildDashedScanButton() {
    return InkWell(
      onTap: _showScanItemsModal,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB).withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFFFDE68A),
            style: BorderStyle.solid,
            width: 1.2,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.add_box_outlined,
              size: 18,
              color: Color(0xFFB45309),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Scan next item or click to add another item',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                '⌘ + Enter',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 4. AI Helper Card
  Widget _buildAiHelperCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Sparkle icon
          const Icon(Icons.auto_awesome, color: Color(0xFFD97706), size: 22),
          const SizedBox(width: 14),

          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Helper',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 8),
                _buildAiCheckItem('Auto-matched 2 of 2 items from PO'),
                const SizedBox(height: 6),
                _buildAiCheckItem('Detected 1 discrepancy (8 Kgs short)'),
                const SizedBox(height: 6),
                _buildAiCheckItem('Verified item conditions'),
              ],
            ),
          ),
          const SizedBox(width: 16),

          // View AI Suggestions Button
          OutlinedButton(
            onPressed: _showAiSuggestionsModal,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB45309),
              side: const BorderSide(color: Color(0xFFF59E0B)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              textStyle: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Text('View AI Suggestions'),
                SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiCheckItem(String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF86EFAC)),
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 11,
            color: Color(0xFF16A34A),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF374151),
            ),
          ),
        ),
      ],
    );
  }

  // 5. Right Sidebar: Receipt Summary Card
  Widget _buildReceiptSummaryCard() {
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
          Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Receipt Summary',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Verify Rate
          _buildSummaryRow(
            label: 'Verify Rate',
            value: '$_verifiedCount / ${_items.length} Verified',
          ),
          const SizedBox(height: 12),

          // Total Expected Units
          _buildSummaryRow(
            label: 'Total Expected Units',
            value: '$_totalExpected Units',
          ),
          const SizedBox(height: 12),

          // Total Received
          _buildSummaryRow(
            label: 'Total Received',
            value: '$_totalReceived Units',
            valueColor: const Color(0xFF16A34A),
          ),
          const SizedBox(height: 12),

          // Total Outstanding
          _buildSummaryRow(
            label: 'Total Outstanding',
            value: '$_totalOutstanding Units',
            valueColor: _totalOutstanding > 0 ? const Color(0xFFD97706) : const Color(0xFF16A34A),
          ),
          const SizedBox(height: 12),

          // Variance
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Variance',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _totalVariance < 0
                      ? const Color(0xFFFEE2E2)
                      : (_totalVariance > 0
                            ? const Color(0xFFE0E7FF)
                            : const Color(0xFFDCFCE7)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _totalVariance == 0 ? '0 Units' : '$_totalVariance Units',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _totalVariance < 0
                        ? const Color(0xFFDC2626)
                        : (_totalVariance > 0
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF16A34A)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow({
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B7280),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: valueColor ?? const Color(0xFF111827),
          ),
        ),
      ],
    );
  }

  // 6. Right Sidebar: Discrepancy Notes Card
  Widget _buildDiscrepancyNotesCard() {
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
          Row(
            children: [
              const Icon(
                Icons.edit_note_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Discrepancy Notes',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: TextField(
              controller: _discrepancyNotesController,
              maxLines: 3,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF374151),
                height: 1.4,
              ),
              decoration: const InputDecoration.collapsed(
                hintText: 'Enter any notes or comments about received items...',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 7. Right Sidebar: Log Received By Card
  Widget _buildLogReceivedByCard() {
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
          Row(
            children: [
              const Icon(
                Icons.person_outline_rounded,
                color: Color(0xFFD97706),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Log Received By',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // User Selector Dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.account_circle_outlined,
                  size: 20,
                  color: Color(0xFF4B5563),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.receivedBy,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF111827),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF9CA3AF),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Timestamp Row
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: Color(0xFF6B7280),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.logTimestamp,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 8. Action Buttons
  Widget _buildActionButtons() {
    final canMutate = !_isLoading &&
        _errorMessage == null &&
        !_isNotFound &&
        _items.isNotEmpty &&
        !_isTerminalStatus &&
        !_isSubmittingReceipt &&
        _unresolvedOp == null &&
        !_hasForeignLock;

    return Column(
      children: [
        if (_isTerminalStatus) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF475569)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This transfer is ${_currentStatus.toUpperCase()}. Receipts are locked.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Complete Receipt - Always executes the guarded line-receipt workflow
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: canMutate ? _showCompleteReceivingModal : null,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: _isSubmittingReceipt
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Complete Receipt'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xFFCBD5E1),
              disabledForegroundColor: const Color(0xFF94A3B8),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Save as Partial
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _isSubmittingReceipt
                ? null
                : () {
                    widget.onSaveDraft?.call();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Draft saved: Partial receiving saved to system.',
                        ),
                        backgroundColor: Color(0xFF181513),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
            icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
            label: const Text('Save as Partial'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF111827),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Print Receiving Report
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _isSubmittingReceipt
                ? null
                : (widget.onPrintReport ?? _showPrintReportModal),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Print Receiving Report'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF111827),
              side: const BorderSide(color: Color(0xFFD1D5DB)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Explicit Operator Intent: Receive All Remaining (NULL payload)
        SizedBox(
          width: double.infinity,
          height: 40,
          child: TextButton.icon(
            onPressed: canMutate ? _showReceiveAllRemainingDialog : null,
            icon: const Icon(Icons.done_all_rounded, size: 16),
            label: const Text('Receive All Remaining'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF475569),
              disabledForegroundColor: const Color(0xFFCBD5E1),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: Color(0xFFDC2626)),
            const SizedBox(height: 16),
            Text(
              'Failed to load transfer manifest',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'An unexpected error occurred while loading transfer lines.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loadTransferDetails,
              icon: const Icon(Icons.refresh_rounded, size: 16),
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

  Widget _buildNotFoundView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_rounded, size: 48, color: Color(0xFF94A3B8)),
            const SizedBox(height: 16),
            Text(
              'Transfer Not Found or Inaccessible',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'The requested stock transfer could not be found or you do not have permission to view it.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7280)),
            ),
            const SizedBox(height: 20),
            if (widget.onNavigateBack != null)
              ElevatedButton(
                onPressed: widget.onNavigateBack,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Back to Transfers'),
              ),
          ],
        ),
      ),
    );
  }

  void _showReceiveAllRemainingDialog() {
    if (_isSubmittingReceipt || _isLoading) return;

    final validationError = _validateReceiptSafety(isReceiveAll: true);
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: const Color(0xFFDC2626),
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
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot initiate receive-all: Active business and authenticated user session required.'),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Receive All Remaining Items?',
          style: GoogleFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF111827),
          ),
        ),
        content: Text(
          'This explicit operator action will mark all remaining unreceived units as fully received in inventory.',
          style: GoogleFonts.inter(fontSize: 13.5, color: const Color(0xFF4B5563)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF64748B))),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_isSubmittingReceipt) return;

              // Immediately before mutation: verify captured context identities and permissions
              final currentBizId = CurrentBusinessService.instance.currentBusinessId;
              final currentLocationGen = CurrentBusinessService.instance.locationGeneration;
              final currentUserId = AuthService.instance.currentUser?.id;
              final isContextValid = currentBizId == capturedBizId &&
                  currentLocationGen == capturedLocationGen &&
                  currentUserId == capturedUserId &&
                  _contextGeneration == capturedContextGen &&
                  widget.transferId == capturedTransferId &&
                  _canManage &&
                  !_hasForeignLock;

              if (!isContextValid) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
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

              // Immediately before mutation: re-validate safety
              final preMutationError = _validateReceiptSafety(isReceiveAll: true);
              if (preMutationError != null) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(preMutationError),
                      backgroundColor: const Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              Navigator.of(ctx).pop();

              // Acquire handler busy lock BEFORE first await to eliminate race windows
              setState(() {
                _isSubmittingReceipt = true;
              });

              final opId = PendingTransferOperationStore.generateOperationId();
              try {
                await PendingTransferOperationStore.instance.recordInFlight(
                  operationId: opId,
                  businessId: capturedBizId,
                  userId: capturedUserId,
                  transferId: widget.transferId,
                  operationType: 'receive_all',
                  payload: {'receive_all': true},
                  baseline: {
                    'status': _currentStatus,
                    'lines': _items.map((i) => {
                      'lineId': i.lineId,
                      'baselineReceivedQty': i.baselineReceivedQty,
                    }).toList(),
                  },
                );
              } catch (e) {
                // FAIL CLOSED: Zero dispatch calls if persistence fails
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
                  });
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
              final postPersistBiz = CurrentBusinessService.instance.currentBusinessId;
              final postPersistLocGen = CurrentBusinessService.instance.locationGeneration;
              final postPersistUid = AuthService.instance.currentUser?.id;
              final postPersistPerm = _canManage;

              if (!mounted ||
                  postPersistBiz != capturedBizId ||
                  postPersistLocGen != capturedLocationGen ||
                  postPersistUid != capturedUserId ||
                  _contextGeneration != capturedContextGen ||
                  widget.transferId != capturedTransferId ||
                  !postPersistPerm) {
                await PendingTransferOperationStore.instance.markOutcomeUncertain(
                  opId,
                  errorDetails: 'Execution halted before dispatch: Business context, location generation, actor, or permissions shifted during journal persistence.',
                );
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Receive-all dispatch halted: Security context or permissions changed.'),
                      backgroundColor: Color(0xFFDC2626),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }

              _checkUnresolvedOperation();

              try {
                await _repo.receiveTransfer(
                  widget.transferId,
                  lineReceipts: null, // Explicit operator action: receive all remaining
                );

                await PendingTransferOperationStore.instance.markConfirmed(opId);
                _checkUnresolvedOperation();

                if (!mounted) return;
                // Guard stale success callbacks
                if (CurrentBusinessService.instance.currentBusinessId != capturedBizId ||
                    CurrentBusinessService.instance.locationGeneration != capturedLocationGen ||
                    AuthService.instance.currentUser?.id != capturedUserId ||
                    _contextGeneration != capturedContextGen ||
                    widget.transferId != capturedTransferId) {
                  return;
                }

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('All remaining units for ${widget.transferId} received successfully.'),
                    backgroundColor: const Color(0xFF181513),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                widget.onCompleteReceiving?.call();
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
                      ? 'Receipt rejected: ${e.toString().replaceAll('Exception: ', '')}'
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
                if (mounted) {
                  setState(() {
                    _isSubmittingReceipt = false;
                    _checkUnresolvedOperation();
                  });
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm Receive All'),
          ),
        ],
      ),
    );
  }
}
