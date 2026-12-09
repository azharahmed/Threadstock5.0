// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../../core/widgets/threadstock_tooltip.dart';

/// Key Performance Indicators row widget.
class KpiSummaryWidget extends StatelessWidget {
  final String salesFormatted;
  final int completedSalesCount;
  final int totalStock;
  final int lowStock;
  final String pendingTransfers;
  final String? locationName;
  final bool showSales;
  final bool showInventory;
  final bool showTransfers;

  const KpiSummaryWidget({
    super.key,
    required this.salesFormatted,
    this.completedSalesCount = 0,
    required this.totalStock,
    required this.lowStock,
    required this.pendingTransfers,
    this.locationName,
    this.showSales = true,
    this.showInventory = true,
    this.showTransfers = true,
  });

  @override
  Widget build(BuildContext context) {
    final scope = (locationName != null && locationName!.isNotEmpty)
        ? locationName!
        : 'All Locations';

    final List<Widget> cards = [];

    if (showSales) {
      cards.add(
        _buildKpiCard(
          icon: Icons.verified_outlined,
          iconColor: const Color(0xFF059669),
          iconBgColor: const Color(0xFFD1FAE5),
          title: "Today's Sales",
          value: salesFormatted,
          secondaryContext: completedSalesCount > 0
              ? '$completedSalesCount completed ${completedSalesCount == 1 ? 'order' : 'orders'}'
              : 'No orders yet today',
          tooltipTitle: "Today's Sales",
          tooltipDesc:
              'Sum of completed sales for today at the selected business/location.',
          accent: TooltipAccent.sales,
        ),
      );
    }

    if (showInventory) {
      cards.add(
        _buildKpiCard(
          icon: Icons.inventory_2_outlined,
          iconColor: const Color(0xFF2563EB),
          iconBgColor: const Color(0xFFDBEAFE),
          title: 'Total Stock',
          scope: scope,
          value: '$totalStock',
          secondaryContext: 'Sellable units • $scope',
          tooltipTitle: 'Total Stock',
          tooltipDesc: 'Available sellable units at the selected location.',
          accent: TooltipAccent.inventory,
        ),
      );

      cards.add(
        _buildKpiCard(
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFDC2626),
          iconBgColor: const Color(0xFFFEE2E2),
          title: 'Low-Stock SKUs',
          value: '$lowStock SKUs',
          secondaryContext: lowStock > 0
              ? 'At or below restock threshold'
              : 'Healthy stock levels',
          tooltipTitle: 'Low-Stock SKUs',
          tooltipDesc:
              'Tracked SKUs at or below their configured low-stock threshold.',
          accent: TooltipAccent.warning,
        ),
      );
    }

    if (showTransfers) {
      cards.add(
        _buildKpiCard(
          icon: Icons.local_shipping_outlined,
          iconColor: const Color(0xFFD97706),
          iconBgColor: const Color(0xFFFEF3C7),
          title: 'Pending Transfers',
          value: pendingTransfers,
          secondaryContext: pendingTransfers == '—' || pendingTransfers == '0'
              ? 'No active transfers'
              : 'In-transit across locations',
          tooltipTitle: 'Pending Transfers',
          tooltipDesc: 'Transfers awaiting completion.',
          accent: TooltipAccent.transfers,
        ),
      );
    }

    if (cards.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(child: cards[i]),
              ],
            ],
          );
        } else if (constraints.maxWidth >= 440 && cards.length >= 2) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[0]),
                  if (cards.length > 1) ...[
                    const SizedBox(width: 12),
                    Expanded(child: cards[1]),
                  ],
                ],
              ),
              if (cards.length > 2) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[2]),
                    if (cards.length > 3) ...[
                      const SizedBox(width: 12),
                      Expanded(child: cards[3]),
                    ],
                  ],
                ),
              ],
            ],
          );
        } else {
          return Column(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                cards[i],
              ],
            ],
          );
        }
      },
    );
  }

  Widget _buildKpiCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String title,
    String? scope,
    required String value,
    required String secondaryContext,
    required String tooltipTitle,
    required String tooltipDesc,
    required TooltipAccent accent,
  }) {
    Widget card = Container(
      constraints: const BoxConstraints(minHeight: 110),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    if (scope != null && scope.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '— $scope',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            secondaryContext,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );

    return ThreadStockTooltip(
      title: tooltipTitle,
      description: tooltipDesc,
      icon: icon,
      accent: accent,
      child: card,
    );
  }
}
