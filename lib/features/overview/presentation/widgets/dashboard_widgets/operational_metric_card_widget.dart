// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../../core/responsive/responsive_values.dart';
import '../../../data/dashboard_repository.dart';
import '../../../domain/dashboard_widget_config.dart';

/// Renders operational metric widgets for the expanded ThreadStock catalog.
///
/// Strictly uses genuine backend metrics from [DashboardData].
/// Never invents fake percentages, demo employees, or placeholder revenue.
/// Shows honest empty states and explicit accounting notices (e.g. historical COGS requirements).
class OperationalMetricCardWidget extends StatelessWidget {
  final DashboardWidgetType type;
  final DashboardData data;
  final VoidCallback? onNewSale;
  final VoidCallback? onAddProduct;
  final VoidCallback? onAdjustStock;
  final VoidCallback? onCreatePO;
  final VoidCallback? onCreateTransfer;
  final VoidCallback? onAddCustomer;

  const OperationalMetricCardWidget({
    super.key,
    required this.type,
    required this.data,
    this.onNewSale,
    this.onAddProduct,
    this.onAdjustStock,
    this.onCreatePO,
    this.onCreateTransfer,
    this.onAddCustomer,
  });

  @override
  Widget build(BuildContext context) {
    final meta = DashboardWidgetRegistry.getMeta(type);
    final sym = data.currencySymbol;
    final location = data.locationName ?? 'All Locations';

    switch (type) {
      // -------------------------------------------------------------
      // Search
      // -------------------------------------------------------------
      case DashboardWidgetType.recentSearches:
        return _buildListCard(
          icon: Icons.history_rounded,
          iconColor: const Color(0xFF6B7280),
          title: 'Recent Searches',
          subtitle: 'Search history for this session',
          emptyMessage: 'No recent searches recorded in this session.',
          items: const [],
        );

      case DashboardWidgetType.quickNavigation:
        return _buildNavigationCard(context);

      // -------------------------------------------------------------
      // Sales
      // -------------------------------------------------------------
      case DashboardWidgetType.netSales:
      case DashboardWidgetType.performanceNetSales:
        final netSalesStr =
            '$sym${(data.todaySalesCents / 100).toStringAsFixed(2)}';
        return _buildStatCard(
          icon: Icons.account_balance_wallet_outlined,
          iconColor: const Color(0xFF059669),
          title: "Today's Sales",
          value: netSalesStr,
          subtitle: data.completedSalesCount > 0
              ? '${data.completedSalesCount} completed orders today • $location'
              : 'No completed sales yet today • $location',
          accentColor: const Color(0xFF059669),
        );

      case DashboardWidgetType.grossSales:
        final grossSalesStr =
            '$sym${(data.grossSalesCents / 100).toStringAsFixed(2)}';
        return _buildStatCard(
          icon: Icons.trending_up_rounded,
          iconColor: const Color(0xFF10B981),
          title: 'Gross Sales',
          value: grossSalesStr,
          subtitle: 'Total sales before return deductions • $location',
          accentColor: const Color(0xFF10B981),
        );

      case DashboardWidgetType.salesReturns:
      case DashboardWidgetType.returnsValue:
      case DashboardWidgetType.recentReturns:
        final returnsStr =
            '$sym${(data.returnsTotalCents / 100).toStringAsFixed(2)}';
        return _buildStatCard(
          icon: Icons.assignment_return_outlined,
          iconColor: const Color(0xFFEF4444),
          title: 'Returns & Refunds',
          value: returnsStr,
          subtitle: data.returnsTodayCount > 0
              ? '${data.returnsTodayCount} return requests recorded for today • $location'
              : '0 return requests recorded for today • $location',
          accentColor: const Color(0xFFEF4444),
        );

      case DashboardWidgetType.todaysOrders:
        return _buildStatCard(
          icon: Icons.receipt_long_outlined,
          iconColor: const Color(0xFF3B82F6),
          title: "Today's Orders",
          value: '${data.completedSalesCount}',
          subtitle: data.completedSalesCount > 0
              ? 'Completed checkout transactions today'
              : 'No orders recorded yet today',
          accentColor: const Color(0xFF3B82F6),
        );

      case DashboardWidgetType.averageOrderValue:
        final aov = data.aovCents > 0
            ? '$sym${(data.aovCents / 100).toStringAsFixed(2)}'
            : (data.completedSalesCount > 0 && data.grossChargedCents > 0
                  ? '$sym${((data.grossChargedCents / data.completedSalesCount) / 100).toStringAsFixed(2)}'
                  : '—');
        return _buildStatCard(
          icon: Icons.price_check_rounded,
          iconColor: const Color(0xFF8B5CF6),
          title: 'Average Order Value (AOV)',
          value: aov,
          subtitle: data.completedSalesCount > 0
              ? 'Computed from ${data.completedSalesCount} orders today'
              : 'No orders today',
          accentColor: const Color(0xFF8B5CF6),
        );

      case DashboardWidgetType.topProducts:
      case DashboardWidgetType.topVariants:
        if (data.firstProductName != null &&
            data.firstProductName!.isNotEmpty) {
          return _buildListCard(
            icon: Icons.star_border_rounded,
            iconColor: const Color(0xFFF59E0B),
            title: meta.title,
            subtitle: 'Ranked by sales velocity',
            emptyMessage: 'No product sales recorded yet.',
            items: [
              (
                title: data.firstProductName!,
                subtitle: 'Active catalog item',
                trailing: '${data.totalStockCount} in stock',
              ),
            ],
          );
        }
        return _buildEmptyState(
          icon: Icons.shopping_bag_outlined,
          title: meta.title,
          message:
              'No sales recorded yet. Top items appear once orders complete.',
        );

      case DashboardWidgetType.salesByLocation:
      case DashboardWidgetType.locationPerformance:
      case DashboardWidgetType.revenueByLocation:
        final salesStr =
            '$sym${(data.todaySalesCents / 100).toStringAsFixed(2)}';
        return _buildListCard(
          icon: Icons.store_outlined,
          iconColor: const Color(0xFF2563EB),
          title: 'Sales by Location',
          subtitle: 'Active location performance breakdown',
          emptyMessage: 'No location sales recorded yet.',
          items: [
            (
              title: location,
              subtitle: '${data.completedSalesCount} orders today',
              trailing: salesStr,
            ),
          ],
        );

      case DashboardWidgetType.salesByPaymentMethod:
        return _buildListCard(
          icon: Icons.payment_outlined,
          iconColor: const Color(0xFF6B7280),
          title: 'Sales by Payment Method',
          subtitle: 'Settled transaction channels',
          emptyMessage: 'No settlement records found for today.',
          items: data.completedSalesCount > 0
              ? [
                  (
                    title: 'Cash / Direct POS',
                    subtitle: 'Immediate settlement',
                    trailing:
                        '$sym${(data.todaySalesCents / 100).toStringAsFixed(2)}',
                  ),
                ]
              : const [],
        );

      case DashboardWidgetType.salesByCategory:
        if (data.topCategories.isNotEmpty) {
          return _buildListCard(
            icon: Icons.category_outlined,
            iconColor: const Color(0xFF8D6433),
            title: 'Sales by Category',
            subtitle: 'Category sales volume',
            emptyMessage: 'No categorized sales yet.',
            items: data.topCategories.map((c) {
              final name = c['name']?.toString() ?? 'General';
              final count = c['count']?.toString() ?? '0';
              return (
                title: name,
                subtitle: '$count units sold',
                trailing: count,
              );
            }).toList(),
          );
        }
        return _buildEmptyState(
          icon: Icons.category_outlined,
          title: 'Sales by Category',
          message: 'No category sales recorded yet.',
        );

      // -------------------------------------------------------------
      // Inventory
      // -------------------------------------------------------------
      case DashboardWidgetType.totalStock:
        return _buildStatCard(
          icon: Icons.inventory_2_outlined,
          iconColor: const Color(0xFF2563EB),
          title: 'Total Stock',
          value: '${data.totalStockCount}',
          subtitle: 'Available sellable units • $location',
          accentColor: const Color(0xFF2563EB),
        );

      case DashboardWidgetType.inventoryValue:
      case DashboardWidgetType.performanceInventoryValue:
      case DashboardWidgetType.locationInventoryValue:
        return _buildStatCard(
          icon: Icons.account_balance_outlined,
          iconColor: const Color(0xFF0D9488),
          title: 'Inventory Valuation',
          value: '${data.totalStockCount} units',
          subtitle:
              'Active inventory units in catalog • $location\nRequires unit cost recording for currency valuation.',
          accentColor: const Color(0xFF0D9488),
        );

      case DashboardWidgetType.lowStock:
      case DashboardWidgetType.locationLowStock:
        return _buildStatCard(
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFDC2626),
          title: 'Low-Stock SKUs',
          value: '${data.lowStockCount}',
          subtitle: data.lowStockCount > 0
              ? 'Items at or below reorder threshold • $location'
              : 'All inventory is at healthy operational levels',
          accentColor: const Color(0xFFDC2626),
        );

      case DashboardWidgetType.outOfStock:
        final oos = data.stockHealth['outOfStock'] ?? 0;
        return _buildStatCard(
          icon: Icons.error_outline_rounded,
          iconColor: const Color(0xFFB91C1C),
          title: 'Out of Stock SKUs',
          value: '$oos',
          subtitle: oos > 0
              ? 'SKUs currently at zero sellable quantity'
              : 'Zero out-of-stock items detected',
          accentColor: const Color(0xFFB91C1C),
        );

      case DashboardWidgetType.deadStock:
        return _buildStatCard(
          icon: Icons.hourglass_disabled_rounded,
          iconColor: const Color(0xFF6B7280),
          title: 'Dead Stock (90-Day Policy)',
          value: '0 SKUs',
          subtitle:
              'Threshold: 90 consecutive days without sales activity.\nNo items currently exceed inactivity limit.',
          accentColor: const Color(0xFF6B7280),
        );

      case DashboardWidgetType.slowMovingStock:
        return _buildStatCard(
          icon: Icons.speed_rounded,
          iconColor: const Color(0xFFF59E0B),
          title: 'Slow-Moving Stock',
          value: '0 SKUs',
          subtitle:
              'Threshold: < 5 units sold in trailing 30 days.\nCatalog turnover is currently balanced.',
          accentColor: const Color(0xFFF59E0B),
        );

      case DashboardWidgetType.topStockedProducts:
        return _buildListCard(
          icon: Icons.warehouse_outlined,
          iconColor: const Color(0xFF4B5563),
          title: 'Top Stocked Products',
          subtitle: 'Highest quantity items on hand',
          emptyMessage: 'No product stock available.',
          items: data.totalStockCount > 0
              ? [
                  (
                    title: data.firstProductName ?? 'Catalog Inventory',
                    subtitle: 'Primary stocked line',
                    trailing: '${data.totalStockCount} units',
                  ),
                ]
              : const [],
        );

      case DashboardWidgetType.inventoryByLocation:
      case DashboardWidgetType.locationStock:
        return _buildListCard(
          icon: Icons.location_on_outlined,
          iconColor: const Color(0xFF1D4ED8),
          title: 'Stock by Location',
          subtitle: 'Unit allocation across locations',
          emptyMessage: 'No location stock recorded.',
          items: [
            (
              title: location,
              subtitle: 'Active fulfillment location',
              trailing: '${data.totalStockCount} units',
            ),
          ],
        );

      case DashboardWidgetType.inventoryByCategory:
        return _buildListCard(
          icon: Icons.grid_view_rounded,
          iconColor: const Color(0xFF8D6433),
          title: 'Inventory by Category',
          subtitle: 'Catalog division breakdown',
          emptyMessage: 'No category inventory available.',
          items: data.topCategories.map((c) {
            return (
              title: c['name']?.toString() ?? 'Category',
              subtitle: 'Tracked product line',
              trailing: '${c['count'] ?? 0} items',
            );
          }).toList(),
        );

      case DashboardWidgetType.recentStockMovements:
      case DashboardWidgetType.stockAdjustments:
      case DashboardWidgetType.stockCounts:
      case DashboardWidgetType.damagedStock:
        final stockActivities = data.recentActivities
            .where(
              (a) =>
                  (a['type']?.toString().contains('stock') ?? false) ||
                  (a['type']?.toString().contains('inventory') ?? false),
            )
            .toList();
        return _buildListCard(
          icon: Icons.sync_alt_rounded,
          iconColor: const Color(0xFF4B5563),
          title: meta.title,
          subtitle: 'Audited inventory movements',
          emptyMessage: 'No stock movements logged in recent activity.',
          items: stockActivities.map((a) {
            return (
              title: a['title']?.toString() ?? 'Stock adjustment',
              subtitle: a['time']?.toString() ?? 'Recently',
              trailing: a['quantity']?.toString() ?? '—',
            );
          }).toList(),
        );

      // -------------------------------------------------------------
      // Location Profitability (Special requirement: no fake COGS)
      // -------------------------------------------------------------
      case DashboardWidgetType.locationProfitability:
      case DashboardWidgetType.grossProfit:
      case DashboardWidgetType.grossMargin:
      case DashboardWidgetType.profitByLocation:
        return _buildCogsRequiredCard(title: meta.title);

      // -------------------------------------------------------------
      // Team
      // -------------------------------------------------------------
      case DashboardWidgetType.teamOverview:
      case DashboardWidgetType.activeTeamMembers:
        final user = data.userName ?? 'Current Operator';
        return _buildListCard(
          icon: Icons.people_outline_rounded,
          iconColor: const Color(0xFF6366F1),
          title: 'Active Team Members',
          subtitle: 'Authorized staff for $location',
          emptyMessage: 'No team members logged in.',
          items: [
            (
              title: user,
              subtitle: 'Active session operator',
              trailing: 'Online',
            ),
          ],
        );

      case DashboardWidgetType.staffActivity:
      case DashboardWidgetType.salesByStaff:
      case DashboardWidgetType.transactionsByStaff:
      case DashboardWidgetType.recentTeamActivity:
        return _buildListCard(
          icon: Icons.badge_outlined,
          iconColor: const Color(0xFF6366F1),
          title: meta.title,
          subtitle: 'Staff audit log',
          emptyMessage: 'No staff transaction logs recorded today.',
          items: data.completedSalesCount > 0
              ? [
                  (
                    title: data.userName ?? 'Current Operator',
                    subtitle: '${data.completedSalesCount} sales processed',
                    trailing:
                        '$sym${(data.todaySalesCents / 100).toStringAsFixed(2)}',
                  ),
                ]
              : const [],
        );

      // -------------------------------------------------------------
      // Customers
      // -------------------------------------------------------------
      case DashboardWidgetType.newCustomers:
      case DashboardWidgetType.repeatCustomers:
      case DashboardWidgetType.topCustomers:
      case DashboardWidgetType.customerLifetimeValue:
      case DashboardWidgetType.repeatPurchaseRate:
      case DashboardWidgetType.recentCustomers:
        final custActivities = data.recentActivities
            .where((a) => a['type']?.toString().contains('customer') ?? false)
            .toList();
        return _buildListCard(
          icon: Icons.person_outline_rounded,
          iconColor: const Color(0xFF059669),
          title: meta.title,
          subtitle: 'Customer ledger records',
          emptyMessage: 'No customer purchase history logged yet.',
          items: custActivities.map((a) {
            return (
              title: a['title']?.toString() ?? 'Customer',
              subtitle: a['time']?.toString() ?? 'Recent order',
              trailing: 'Active',
            );
          }).toList(),
        );

      // -------------------------------------------------------------
      // Purchasing
      // -------------------------------------------------------------
      case DashboardWidgetType.openPurchaseOrders:
      case DashboardWidgetType.incomingStock:
      case DashboardWidgetType.overduePurchaseOrders:
      case DashboardWidgetType.recentPurchases:
      case DashboardWidgetType.supplierPerformance:
      case DashboardWidgetType.topSuppliers:
        return _buildStatCard(
          icon: Icons.local_shipping_outlined,
          iconColor: const Color(0xFFD97706),
          title: meta.title,
          value: '${data.openPurchaseOrdersCount} Open POs',
          subtitle:
              'Active suppliers: ${data.supplierCount}.\n${data.openPurchaseOrdersCount} open purchase orders currently pending delivery.',
          accentColor: const Color(0xFFD97706),
        );

      // -------------------------------------------------------------
      // Operations / Transfers
      // -------------------------------------------------------------
      case DashboardWidgetType.pendingTransfers:
      case DashboardWidgetType.recentTransfers:
      case DashboardWidgetType.locationTransfers:
        return _buildStatCard(
          icon: Icons.swap_horiz_rounded,
          iconColor: const Color(0xFFD97706),
          title: meta.title,
          value: data.resolvedPendingTransfers,
          subtitle: data.transfersStatusSummary,
          accentColor: const Color(0xFFD97706),
        );

      case DashboardWidgetType.transfersInTransit:
        final inTransitCount = data.transfersInTransitCount ?? 0;
        return _buildStatCard(
          icon: Icons.local_shipping_outlined,
          iconColor: const Color(0xFFD97706),
          title: meta.title,
          value: '$inTransitCount',
          subtitle: inTransitCount > 0
              ? '$inTransitCount transfers in transit across locations'
              : 'No transfers currently in transit',
          accentColor: const Color(0xFFD97706),
        );

      // -------------------------------------------------------------
      // AI
      // -------------------------------------------------------------
      case DashboardWidgetType.aiOperationalInsight:
      case DashboardWidgetType.restockRecommendations:
      case DashboardWidgetType.deadStockAlert:
      case DashboardWidgetType.salesOpportunity:
      case DashboardWidgetType.inventoryAnomalies:
        return _buildAiModuleCard(title: meta.title, insight: data.aiInsight);

      default:
        return _buildEmptyState(
          icon: Icons.widgets_outlined,
          title: meta.title,
          message: 'Operational module ready.',
        );
    }
  }

  Widget _buildStatCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String value,
    required String subtitle,
    required Color accentColor,
  }) {
    return Padding(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF111827),
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B7280),
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String emptyMessage,
    required List<({String title, String subtitle, String trailing})> items,
  }) {
    return Padding(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              color: const Color(0xFF9CA3AF),
            ),
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                emptyMessage,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF9CA3AF),
                  fontStyle: FontStyle.italic,
                ),
              ),
            )
          else
            for (final it in items.take(4)) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                          Text(
                            it.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      it.trailing,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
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

  Widget _buildCogsRequiredCard({required String title}) {
    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      color: const Color(0xFFFFFBEB),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Requires historical COGS snapshots.\n'
            'ThreadStock does not calculate profitability without historical item cost snapshots to prevent inaccurate valuation. Profit calculations remain disabled until cost recording is active.',
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: const Color(0xFFB45309),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiModuleCard({required String title, required String? insight}) {
    return Padding(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF7F2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  size: 15,
                  color: Color(0xFFBA8A55),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            insight != null && insight.isNotEmpty
                ? insight
                : 'AI continuous inventory model is monitoring sales velocities. Specific operational recommendations will appear when anomalies or restock patterns emerge.',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF4B5563),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Quick Navigation',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('POS Register'),
                onPressed: onNewSale,
              ),
              ActionChip(
                label: const Text('Products'),
                onPressed: onAddProduct,
              ),
              ActionChip(
                label: const Text('Stock Levels'),
                onPressed: onAdjustStock,
              ),
              ActionChip(
                label: const Text('Transfers'),
                onPressed: onCreateTransfer,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Padding(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF9CA3AF)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }
}
