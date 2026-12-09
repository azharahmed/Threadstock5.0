import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../data/pending_purchase_order_receipt_store.dart';
import '../../data/purchasing_repository.dart';
import 'purchase_order_status_badge.dart';
import 'receive_items_modal.dart';

/// Authoritative Dynamic Purchase Order Detail View.
///
/// Features:
/// - Real PO data loaded via [PurchasingRepository.getPurchaseOrderDetail]
/// - Real receiving history loaded via [PurchasingRepository.getPurchaseOrderReceiptHistory]
/// - Status-aware "Receive Items" action with contextual explanations for disabled states
/// - Line items table displaying historical PO snapshots and derived receiving states
/// - Expandable receiving history cards with friendly user names and timestamps
/// - Luxury ThreadStock functional aesthetic (warm ivory, charcoal, gold accents, Inter typography)
/// - Responsive layout (desktop, tablet, mobile) with zero RenderFlex overflow
class PurchaseOrderDetailView extends StatefulWidget {
  const PurchaseOrderDetailView({
    super.key,
    required this.purchaseOrderId,
    this.onBackToOverview,
    this.onOrderUpdated,
    this.repository,
  });

  final String purchaseOrderId;
  final VoidCallback? onBackToOverview;
  final VoidCallback? onOrderUpdated;
  final PurchasingRepository? repository;

  @override
  State<PurchaseOrderDetailView> createState() =>
      _PurchaseOrderDetailViewState();
}

class _PurchaseOrderDetailViewState extends State<PurchaseOrderDetailView> {
  bool _isLoading = true;
  String? _errorMessage;
  PurchaseOrderDetail? _po;
  List<PurchaseOrderReceipt> _receipts = const [];
  int _loadGeneration = 0;

  PurchasingRepository get _repo =>
      widget.repository ?? PurchasingRepository.instance;

  @override
  void initState() {
    super.initState();
    _loadData();
    InventoryChangeNotifier.instance.addListener(_loadData);
  }

  @override
  void dispose() {
    InventoryChangeNotifier.instance.removeListener(_loadData);
    super.dispose();
  }

  @override
  void didUpdateWidget(PurchaseOrderDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.purchaseOrderId != widget.purchaseOrderId) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final gen = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final po = await _repo.getPurchaseOrderDetail(widget.purchaseOrderId);
      final receipts = await _repo.getPurchaseOrderReceiptHistory(
        widget.purchaseOrderId,
      );
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _po = po;
        _receipts = receipts;
        _isLoading = false;
      });
    } on PurchaseOrderNotFoundException {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _errorMessage = 'Purchase order not found';
        _isLoading = false;
      });
    } on PurchasingPermissionDeniedException {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _errorMessage =
            'You do not have permission to view this purchase order.';
        _isLoading = false;
      });
    } on PurchasingException catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _errorMessage = e.userMessage;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _errorMessage = 'Failed to load purchase order details.';
        _isLoading = false;
      });
    }
  }

  void _openReceiveModal() {
    final po = _po;
    if (po == null) return;

    if (!po.isReceivable) {
      _showDisabledReceivingReason(po.status);
      return;
    }

    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReceiveItemsModal(
        po: po,
        repository: _repo,
        onReceiptSuccess: () {
          _loadData();
          widget.onOrderUpdated?.call();
        },
      ),
    );
  }

  void _showDisabledReceivingReason(String status) {
    if (!AuthorizationService.instance.canAny(
      ['purchasing.receive', 'purchasing.manage'],
    )) {
      _showFeedback(
        'You do not have permission to receive inventory (purchasing.receive required).',
      );
      return;
    }

    final String message;
    switch (status.toLowerCase()) {
      case 'draft':
        message = 'Submit this purchase order before receiving inventory.';
        break;
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        message =
            'This purchase order must be approved before inventory can be received.';
        break;
      case 'received':
        message = 'All ordered units have been received.';
        break;
      case 'cancelled':
      case 'rejected':
        message = 'Cancelled purchase orders cannot receive inventory.';
        break;
      default:
        message = 'Inventory cannot be received for this purchase order.';
    }

    _showFeedback(message);
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _formatCurrency(int cents) {
    final amount = cents / 100;
    if (amount >= 1000) {
      return '₹${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    return DateFormat('MMM d, yyyy').format(dt.toLocal());
  }

  String _formatDateTime(DateTime dt) {
    return DateFormat('MMM d, yyyy • h:mm a').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return _buildLoadingScaffold();
    }

    if (_errorMessage != null || _po == null) {
      return _buildErrorScaffold();
    }

    final po = _po!;
    final bizId = po.businessId.isNotEmpty
        ? po.businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');
    final unresolved = PendingPurchaseOrderReceiptStore.instance
        .getUnresolvedForPo(
          purchaseOrderId: po.id,
          businessId: bizId,
        );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (unresolved != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.pending_actions_rounded,
                        color: Color(0xFFD97706),
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Unresolved receipt transaction (${unresolved.operationId.substring(0, 8)}...) detected for this purchase order. Click "Receive Items" to safely reconcile.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // 1. Authoritative Page Header
              _buildPageHeader(po),
              const SizedBox(height: 24),

              // 2. Purchase Order Summary Cards
              _buildSummaryGrid(po),
              const SizedBox(height: 24),

              // 3. Line Items Table Card
              _buildLineItemsCard(po),
              const SizedBox(height: 28),

              // 4. Receiving History Card
              _buildReceivingHistoryCard(po),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // HEADER
  // ========================================================
  Widget _buildPageHeader(PurchaseOrderDetail po) {
    final policy = PurchaseOrderActionPolicy.forDetail(po);

    return ThreadStockPageHeader(
      title: 'Purchase Order',
      titleBadge: PurchaseOrderStatusBadge(status: po.status),
      subtitle:
          '${po.poNumber} • ${po.supplierName ?? '—'} • ${po.destinationLocationName ?? '—'}',
      breadcrumb: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: widget.onBackToOverview,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'Purchasing',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: Color(0xFFB5ABA0),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: widget.onBackToOverview,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'Purchase Orders',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: Color(0xFFB5ABA0),
            ),
            const SizedBox(width: 4),
            Text(
              po.poNumber,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E1C1A),
              ),
            ),
          ],
        ),
      ),
      actions: [
        // Refresh Button
        OutlinedButton.icon(
          onPressed: _loadData,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Refresh'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF1E1C1A),
            side: const BorderSide(color: Color(0xFFDFD4C5)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            textStyle: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),

        // Approve Button (Only visible when permitted by status & role)
        if (policy.canApprove) ...[
          ElevatedButton.icon(
            onPressed: () async {
              try {
                await _repo.approvePurchaseOrder(po.id);
                _showFeedback('Purchase Order ${po.poNumber} approved.');
                unawaited(_loadData());
                widget.onOrderUpdated?.call();
              } catch (e) {
                _showFeedback(
                  e is PurchasingException
                      ? e.userMessage
                      : 'Failed to approve: $e',
                );
              }
            },
            icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
            label: const Text('Approve'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF241E18),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],

        // Reject Button (Only visible when permitted by status & role)
        if (policy.canReject) ...[
          OutlinedButton.icon(
            onPressed: () async {
              try {
                await _repo.rejectPurchaseOrder(po.id);
                _showFeedback('Purchase Order ${po.poNumber} rejected.');
                unawaited(_loadData());
                widget.onOrderUpdated?.call();
              } catch (e) {
                _showFeedback(
                  e is PurchasingException
                      ? e.userMessage
                      : 'Failed to reject: $e',
                );
              }
            },
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Color(0xFFB83A28),
            ),
            label: Text(
              'Reject',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFB83A28),
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB83A28),
              side: const BorderSide(color: Color(0xFFEADBCA)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],

        // Receive Items Button
        Tooltip(
          message: policy.canReceiveItems
              ? 'Receive incoming units against this purchase order'
              : (policy.receiveDisabledReason ??
                  _getReceivingDisabledTooltip(po.status)),
          child: ElevatedButton.icon(
            onPressed: policy.canReceiveItems
                ? _openReceiveModal
                : () => _showDisabledReceivingReason(po.status),
            icon: const Icon(Icons.inventory_2_outlined, size: 16),
            label: const Text('Receive Items'),
            style: ElevatedButton.styleFrom(
              backgroundColor: policy.canReceiveItems
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFFE2DDD7),
              foregroundColor: policy.canReceiveItems
                  ? Colors.white
                  : const Color(0xFF8A8275),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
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

  String _getReceivingDisabledTooltip(String status) {
    if (!AuthorizationService.instance.canAny(
      ['purchasing.receive', 'purchasing.manage'],
    )) {
      return 'You do not have permission to receive inventory (purchasing.receive required)';
    }
    switch (status.toLowerCase()) {
      case 'draft':
        return 'Submit this purchase order before receiving inventory';
      case 'awaiting_approval':
      case 'pending_approval':
        return 'This purchase order must be approved before receiving';
      case 'received':
        return 'All ordered units have been received';
      case 'cancelled':
        return 'Cancelled purchase orders cannot receive inventory';
      default:
        return 'Cannot receive items in current state';
    }
  }

  // ========================================================
  // SUMMARY METRICS GRID
  // ========================================================
  Widget _buildSummaryGrid(PurchaseOrderDetail po) {
    final receivedValueCents = po.lines.fold<int>(
      0,
      (sum, l) => sum + (l.receivedQuantity * l.unitCostCents),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 800;
        final isMid = constraints.maxWidth < 1100;

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withValues(alpha: 0.03),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Metadata Row
              Wrap(
                spacing: 24,
                runSpacing: 16,
                children: [
                  _buildMetaCell('Supplier', po.supplierName ?? '—'),
                  _buildMetaCell('Ship To', po.destinationLocationName ?? '—'),
                  _buildMetaCell('Created Date', _formatDate(po.createdAt)),
                  _buildMetaCell(
                    'Expected Delivery',
                    po.expectedDeliveryDate != null &&
                            po.expectedDeliveryDate!.isNotEmpty
                        ? po.expectedDeliveryDate!
                        : '—',
                  ),
                  _buildMetaCell(
                    'Reference',
                    po.reference != null && po.reference!.isNotEmpty
                        ? po.reference!
                        : '—',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(height: 1, color: Color(0xFFF1EAE0)),
              const SizedBox(height: 18),

              // Quantities & Financial Row
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: isCompact ? 2 : (isMid ? 3 : 5),
                crossAxisSpacing: 16,
                mainAxisSpacing: 12,
                childAspectRatio: isCompact ? 2.2 : 2.5,
                children: [
                  _buildKpiCard(
                    'Total PO Value',
                    _formatCurrency(po.totalAmountCents),
                  ),
                  _buildKpiCard(
                    'Received Value',
                    _formatCurrency(receivedValueCents),
                    color: const Color(0xFF236E3F),
                  ),
                  _buildKpiCard('Ordered Units', '${po.totalOrderedQuantity}'),
                  _buildKpiCard(
                    'Received Units',
                    '${po.totalReceivedQuantity}',
                    color: const Color(0xFF236E3F),
                  ),
                  _buildKpiCard(
                    'Remaining Units',
                    '${po.totalRemainingQuantity}',
                    color: po.totalRemainingQuantity > 0
                        ? const Color(0xFFBA8A55)
                        : const Color(0xFF5E574E),
                  ),
                ],
              ),

              if (po.notes != null && po.notes!.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF7F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEADBCA)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.notes_rounded,
                        size: 16,
                        color: Color(0xFFBA8A55),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          po.notes!,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: const Color(0xFF423B33),
                            height: 1.45,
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
      },
    );
  }

  Widget _buildMetaCell(String label, String value) {
    return SizedBox(
      width: 170,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEDE5DA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color ?? const Color(0xFF1E1C1A),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // LINE ITEMS TABLE CARD
  // ========================================================
  Widget _buildLineItemsCard(PurchaseOrderDetail po) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  'Line Items (${po.lines.length})',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                Text(
                  '${po.totalReceivedQuantity}/${po.totalOrderedQuantity} Units Received',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFEDE5DA)),

          // Horizontally Scrollable Table
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 960,
              child: Column(
                children: [
                  // Table Header Row
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    color: const Color(0xFFFAF8F5),
                    child: Row(
                      children: [
                        _buildTh('Product', flex: 4),
                        _buildTh('SKU', flex: 2),
                        _buildTh('Ordered', flex: 1, align: TextAlign.right),
                        _buildTh('Received', flex: 1, align: TextAlign.right),
                        _buildTh('Remaining', flex: 1, align: TextAlign.right),
                        _buildTh('Unit Cost', flex: 2, align: TextAlign.right),
                        _buildTh('Total', flex: 2, align: TextAlign.right),
                        _buildTh('Status', flex: 2, align: TextAlign.center),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFEDE5DA)),

                  // Line Items Rows - Note: Calm luxury rows without heavy gray hover fills
                  if (po.lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                        child: Text(
                          'No line items found for this purchase order.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF7E766B),
                          ),
                        ),
                      ),
                    )
                  else
                    ...po.lines.map((line) => _buildLineTableRow(line)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTh(
    String title, {
    required int flex,
    TextAlign align = TextAlign.left,
  }) {
    return Expanded(
      flex: flex,
      child: Text(
        title,
        textAlign: align,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF7E766B),
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildLineTableRow(PurchaseOrderLineDetail line) {
    final variantLabel = [
      line.color,
      line.size,
    ].where((s) => s != null && s.isNotEmpty).join(' / ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFF1EAE0), width: 1.0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Product Thumbnail & Name
          Expanded(
            flex: 4,
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 38,
                    height: 38,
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                      if (variantLabel.isNotEmpty)
                        Text(
                          variantLabel,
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
              ],
            ),
          ),

          // SKU
          Expanded(
            flex: 2,
            child: Text(
              line.sku ?? '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),

          // Ordered
          Expanded(
            flex: 1,
            child: Text(
              '${line.orderedQuantity}',
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1E1C1A),
              ),
            ),
          ),

          // Received
          Expanded(
            flex: 1,
            child: Text(
              '${line.receivedQuantity}',
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF236E3F),
              ),
            ),
          ),

          // Remaining
          Expanded(
            flex: 1,
            child: Text(
              '${line.remainingQuantity}',
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: line.remainingQuantity > 0
                    ? const Color(0xFFB56A18)
                    : const Color(0xFF7E766B),
              ),
            ),
          ),

          // Unit Cost
          Expanded(
            flex: 2,
            child: Text(
              _formatCurrency(line.unitCostCents),
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),

          // Total Cost
          Expanded(
            flex: 2,
            child: Text(
              _formatCurrency(line.totalCostCents),
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E1C1A),
              ),
            ),
          ),

          // Status Badge
          Expanded(
            flex: 2,
            child: Center(child: _buildLineReceivingBadge(line.receivingState)),
          ),
        ],
      ),
    );
  }

  Widget _buildLineReceivingBadge(LineReceivingState state) {
    final String label;
    final Color bg;
    final Color text;
    final Color border;

    switch (state) {
      case LineReceivingState.awaitingReceipt:
        label = 'Awaiting Receipt';
        bg = const Color(0xFFFAF7F2);
        text = const Color(0xFF7E766B);
        border = const Color(0xFFEADBCA);
        break;
      case LineReceivingState.partiallyReceived:
        label = 'Partially Received';
        bg = const Color(0xFFFFF3E6);
        text = const Color(0xFFB56A18);
        border = const Color(0xFFF7D8B5);
        break;
      case LineReceivingState.received:
        label = 'Received';
        bg = const Color(0xFFEBF7EE);
        text = const Color(0xFF236E3F);
        border = const Color(0xFFBEE4C8);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
  }

  // ========================================================
  // RECEIVING HISTORY CARD
  // ========================================================
  Widget _buildReceivingHistoryCard(PurchaseOrderDetail po) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                'Receiving History',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              if (_receipts.isNotEmpty)
                Text(
                  '${_receipts.length} ${_receipts.length == 1 ? 'receipt recorded' : 'receipts recorded'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7E766B),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),

          if (_receipts.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF8F5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFEDE5DA)),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      size: 28,
                      color: Color(0xFFBA8A55),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No inventory has been received for this purchase order yet.',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF5E574E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Received shipments and warehouse receipts will appear here.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF8A8275),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._receipts.map(_buildReceiptCard),
        ],
      ),
    );
  }

  Widget _buildReceiptCard(PurchaseOrderReceipt receipt) {
    final receivedByLabel =
        (receipt.receivedByName != null && receipt.receivedByName!.isNotEmpty)
        ? receipt.receivedByName!
        : 'Team member';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEDE5DA)),
      ),
      child: Material(
        color: Colors.transparent,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: false,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFEBF7EE),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBEE4C8)),
              ),
              child: const Icon(
                Icons.check_circle_outline_rounded,
                color: Color(0xFF236E3F),
                size: 20,
              ),
            ),
            title: Text(
              _formatDateTime(receipt.receivedAt),
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E1C1A),
              ),
            ),
            subtitle: Text(
              'Received by $receivedByLabel • ${receipt.lines.length} lines • ${receipt.totalQuantity} units',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF7E766B),
              ),
            ),
            children: [
              const Divider(height: 1, color: Color(0xFFEADBCA)),
              const SizedBox(height: 10),
              ...receipt.lines.map((line) {
                final variantLabel = [
                  line.color,
                  line.size,
                ].where((s) => s != null && s.isNotEmpty).join(' / ');
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${line.productName ?? 'Product'}${variantLabel.isNotEmpty ? ' — $variantLabel' : ''}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF3E3832),
                          ),
                        ),
                      ),
                      Text(
                        '+${line.quantity}',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF236E3F),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // LOADING & ERROR SCAFFOLDS
  // ========================================================
  Widget _buildLoadingScaffold() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ThreadStockPageHeader(
              title: 'Purchase Order',
              subtitle: 'Loading purchase order details...',
            ),
            const SizedBox(height: 48),
            const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFFBA8A55),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorScaffold() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: Center(
          child: Container(
            width: 480,
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE8DFD3)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2A231A).withValues(alpha: 0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFBF0EF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    size: 26,
                    color: Color(0xFFA6392D),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _errorMessage ?? 'Purchase order not found',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'The requested purchase order could not be located or access is restricted.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF7E766B),
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: widget.onBackToOverview,
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Back to Purchase Orders'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E1C1A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
