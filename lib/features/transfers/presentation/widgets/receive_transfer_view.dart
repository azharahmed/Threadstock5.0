import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../data/transfers_repository.dart';
import '../../data/pending_transfer_operation_store.dart';

part 'receive_transfer_parts/receive_transfer_models.dart';
part 'receive_transfer_parts/receive_transfer_reconciliation.dart';
part 'receive_transfer_parts/receive_transfer_modals.dart';
part 'receive_transfer_parts/receive_transfer_receiving_table.dart';
part 'receive_transfer_parts/receive_transfer_summary_and_actions.dart';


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
  void _updateState(VoidCallback fn) => setState(fn);
  TransfersRepository get _repo => widget.repository ?? TransfersRepository.instance;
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


  final List<String> _conditionOptions = [
    'Good Condition',
    '8 Missing',
    'Missing',
    'Damaged',
    'Wrong Item',
  ];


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


  bool get _hasDirtyReceiptState => _items.any((i) => i.receivedQty > 0);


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


}
