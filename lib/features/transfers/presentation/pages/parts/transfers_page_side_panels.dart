// ignore_for_file: deprecated_member_use
part of '../transfers_page.dart';

extension _TransfersPageSidePanels on _TransfersPageState {
  // 5. RIGHT PANEL - CARD 1: AI AUTO-REPLENISHMENT
  // ========================================================
  Widget _buildAiAutoReplenishmentCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.1),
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
          // Header: AI Auto-Replenishment
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: Color(0xFFBA8A55),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'AI Auto-Replenishment',
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF946A36),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Inset Honest Box
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _transfers.isNotEmpty
                      ? 'Stock balancing active'
                      : 'Transfer Intelligence',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _locations.length < 2
                      ? 'Add another location before creating an inter-location transfer.'
                      : 'Create a transfer to move physical stock between your store locations.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF5E574E),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 6. RIGHT PANEL - CARD 2: TRANSFER DETAILS
  // ========================================================
  Widget _buildTransferDetailsCard(_StockTransfer transfer) {
    return Container(
      padding: const EdgeInsets.all(20),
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
          // Header: Transfer Details + More
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Transfer Details',
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.more_horiz_rounded, size: 18),
                color: const Color(0xFF7E766B),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _showFeedback('Transfer actions menu'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Transfer ID
          _buildDetailRow('Transfer ID', transfer.transferNumber, isBold: true),
          const SizedBox(height: 10),

          // From
          _buildDetailRow('From', transfer.fromLocation),
          const SizedBox(height: 10),

          // To
          _buildDetailRow('To', transfer.toLocation),
          const SizedBox(height: 10),

          // Created On
          _buildDetailRow('Created On', transfer.createdTimestamp),
          const SizedBox(height: 10),

          // ETA
          _buildDetailRow('ETA', transfer.eta),
          const SizedBox(height: 10),

          // Total Styles & Total Units
          Builder(
            builder: (context) {
              final bool detailsLoaded =
                  _sidePanelLoadedTransferId == transfer.id &&
                  !_isLoadingSidePanel &&
                  _sidePanelError == null;
              final String stylesText;
              final String unitsText;

              if (detailsLoaded) {
                stylesText = '${_sidePanelItems.length}';
                unitsText = '${_sidePanelTotalUnits ?? 0}';
              } else if (_isLoadingSidePanel) {
                stylesText = transfer.totalItems > 0
                    ? '${transfer.totalItems}'
                    : '…';
                unitsText = transfer.totalUnits > 0
                    ? '${transfer.totalUnits}'
                    : '…';
              } else {
                stylesText = transfer.totalItems > 0
                    ? '${transfer.totalItems}'
                    : '${transfer.items.length}';
                unitsText = transfer.totalUnits > 0
                    ? '${transfer.totalUnits}'
                    : (transfer.items.isNotEmpty
                          ? '${transfer.items.length}'
                          : '—');
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDetailRow('Total Styles', stylesText),
                  const SizedBox(height: 10),
                  _buildDetailRow('Total Units', unitsText),
                  const SizedBox(height: 10),
                ],
              );
            },
          ),

          // Status Badge Row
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: transfer.statusBg,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  transfer.status,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: transfer.statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Items Header with authoritative count
          Builder(
            builder: (context) {
              final bool detailsLoaded =
                  _sidePanelLoadedTransferId == transfer.id &&
                  !_isLoadingSidePanel &&
                  _sidePanelError == null;
              final String countDisplay;

              if (detailsLoaded) {
                countDisplay = '${_sidePanelItems.length}';
              } else if (_isLoadingSidePanel) {
                countDisplay = '…';
              } else if (_sidePanelError != null) {
                countDisplay = '—';
              } else if (transfer.totalItems > 0) {
                countDisplay = '${transfer.totalItems}';
              } else if (transfer.items.isNotEmpty) {
                countDisplay = '${transfer.items.length}';
              } else {
                countDisplay = '0';
              }

              return Text(
                'Items ($countDisplay)',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              );
            },
          ),
          const SizedBox(height: 12),

          // Side panel items list / loading / error states
          if (_isLoadingSidePanel &&
              _sidePanelItems.isEmpty &&
              transfer.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFBA8A55),
                  ),
                ),
              ),
            )
          else if (_sidePanelError != null &&
              _sidePanelItems.isEmpty &&
              transfer.items.isEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _sidePanelError!,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () => _loadSidePanelDetails(transfer.id),
                    child: Text(
                      'Retry loading items',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFBA8A55),
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            ...(((_sidePanelLoadedTransferId == transfer.id &&
                        !_isLoadingSidePanel &&
                        _sidePanelError == null)
                    ? _sidePanelItems
                    : (_sidePanelItems.isNotEmpty
                          ? _sidePanelItems
                          : transfer.items))
                .map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            width: 42,
                            height: 42,
                            color: const Color(0xFF1A2740),
                            child: Image.asset(
                              item.imageAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Icon(
                                    Icons.checkroom_rounded,
                                    color: Color(0xFFBA8A55),
                                    size: 20,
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
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                              if (item.variant.isNotEmpty) ...[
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
                })),
            if ((_sidePanelLoadedTransferId == transfer.id &&
                    !_isLoadingSidePanel &&
                    _sidePanelError == null)
                ? _sidePanelItems.isEmpty
                : (_sidePanelItems.isEmpty && transfer.items.isEmpty))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No items recorded for this transfer',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 14),

          // View all items link
          InkWell(
            onTap: () => _openTransferDetail(transfer.id),
            child: Row(
              children: [
                Text(
                  'View all items',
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
          // Open Order Details Primary Button
          SizedBox(
            width: double.infinity,
            height: 38,
            child: ElevatedButton.icon(
              key: const ValueKey('open_order_detail_btn'),
              onPressed: () => _openTransferDetail(transfer.id),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(
                'Open Order Details',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // View Transfer History Outlined Button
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
                onTap: () => _showFeedback('Transfer audit history opened.'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.access_time_rounded,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'View Transfer History',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false}) {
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
