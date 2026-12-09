// ignore_for_file: deprecated_member_use
part of '../purchasing_page.dart';

extension _PurchasingPageDetailPanel on _PurchasingPageState {
  // 5. RIGHT PO DETAIL PANEL
  // ========================================================
  Widget _buildDetailPanel(_PurchaseOrder po) {
    return Container(
      key: const Key('po_detail_panel'),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: PO-4098 Details + More / Close
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '${po.poNumber} Details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.more_horiz_rounded, size: 18),
                    color: const Color(0xFF7E766B),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _showFeedback('More actions menu'),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: const Color(0xFF7E766B),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _updateState(() => _selectedPoId = ''),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Supplier
          Text(
            'Supplier',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  po.supplier,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => _showFeedback('Navigating to supplier details'),
                child: Row(
                  children: [
                    Text(
                      'View Supplier',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFFBA8A55),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: Color(0xFFBA8A55),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Destination
          Text(
            'Destination',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            po.destination,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 14),

          // Expected Date
          Text(
            'Expected Date',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                po.eta,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: Color(0xFF6B6358),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Items (2)
          Text(
            'Items (${po.items.length})',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 10),
          ...po.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 40,
                      height: 40,
                      color: const Color(0xFFF5EFEB),
                      child: SafeImage(
                        source: item.imageUrl,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.checkroom_rounded,
                        iconColor: const Color(0xFFBA8A55),
                        fallbackColor: const Color(0xFFF5EFEB),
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
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.variant,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF7E766B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.quantity,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E1C1A),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          const Divider(color: Color(0xFFEADBCA), height: 1),
          const SizedBox(height: 14),

          // Total Items
          _buildSummaryRow('Total Items', po.itemsSummary),
          const SizedBox(height: 8),

          // Total Value
          _buildSummaryRow('Total Value', po.totalValue, isBold: true),
          const SizedBox(height: 8),

          // Status Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Status',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7E766B),
                ),
              ),
              PurchaseOrderStatusBadge(
                status: po.rawStatus.isNotEmpty ? po.rawStatus : po.status,
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Ordered Units
          _buildSummaryRow('Ordered Units', '${po.orderedQuantity}'),
          const SizedBox(height: 8),

          // Received Units
          _buildSummaryRow('Received Units', '${po.receivedQuantity}'),
          const SizedBox(height: 8),

          // Remaining Units
          _buildSummaryRow('Remaining Units', '${po.remainingQuantity}'),
          const SizedBox(height: 8),

          // Reference
          if (po.reference.isNotEmpty && po.reference != '—') ...[
            _buildSummaryRow('Reference', po.reference),
            const SizedBox(height: 8),
          ],

          // Created By
          _buildSummaryRow('Created By', po.createdBy),
          const SizedBox(height: 8),

          // Created On
          _buildSummaryRow('Created On', po.createdOn),
          const SizedBox(height: 14),

          // Notes
          Text(
            'Notes',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Text(
              po.notes.isNotEmpty ? po.notes : 'No notes attached.',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF423B33),
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 18),

          // ==========================================
          // ACTION BUTTONS VIA CANONICAL ACTION POLICY
          // ==========================================
          () {
            final policy = po.policy();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Inconsistency alert
                if (policy.statusInconsistencyWarning != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            policy.statusInconsistencyWarning!,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF991B1B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Receive Purchase Order Button
                if (policy.canReceiveItems) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F7A46),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _handleReceivePurchaseOrder(po),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.inventory_2_outlined,
                                size: 17,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  po.rawStatus.toLowerCase() ==
                                          'partially_received'
                                      ? 'Receive Remaining Items'
                                      : 'Receive Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Approve Purchase Order Button
                if (policy.canApprove) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF241E18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () =>
                            _handleApprovePurchaseOrder(po.id, po.poNumber),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 17,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Approve Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Reject PO Button
                if (policy.canReject) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEADBCA)),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () =>
                            _handleRejectPurchaseOrder(po.id, po.poNumber),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: Color(0xFFB83A28),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Reject PO',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFB83A28),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Return to Supplier Button
                if (policy.canReturnToSupplier) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFDFD4C5)),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _updateState(() {
                            _selectedPoId = po.id;
                            _selectedPoNumber = po.poNumber;
                            _mode = PurchasingViewMode.returnToSupplier;
                            widget.onTitleChanged?.call('Return to Supplier');
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.assignment_return_outlined,
                                size: 16,
                                color: Color(0xFF1E1C1A),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Return to Supplier',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // View Full Purchase Order Button
                if (policy.canViewDetails) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: (policy.canApprove || policy.canReceiveItems)
                          ? Colors.white
                          : const Color(0xFF1E1C1A),
                      borderRadius: BorderRadius.circular(8),
                      border: (policy.canApprove || policy.canReceiveItems)
                          ? Border.all(color: const Color(0xFFDFD4C5))
                          : null,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _updateState(() {
                            _selectedPoId = po.id;
                            _selectedPoNumber = po.poNumber;
                            _mode = PurchasingViewMode.poDetail;
                          });
                          widget.onTitleChanged?.call('PO ${po.poNumber}');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                size: 16,
                                color:
                                    (policy.canApprove ||
                                        policy.canReceiveItems)
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'View Full Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        (policy.canApprove ||
                                            policy.canReceiveItems)
                                        ? const Color(0xFF1E1C1A)
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          }(),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF7E766B),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: GoogleFonts.inter(
              fontSize: isBold ? 13.5 : 12.5,
              fontWeight: isBold ? FontWeight.w600 : FontWeight.w500,
              color: const Color(0xFF1E1C1A),
            ),
          ),
        ),
      ],
    );
  }
}
